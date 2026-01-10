#!/bin/bash

# Sandbox Monitor Script
# Monitors filesystem changes and network activity during Python script execution

set -e

# Log files
LOG_FILE="/sandbox/logs/events.log"
SUMMARY_FILE="/sandbox/logs/summary.log"
NETWORK_LOG="/sandbox/logs/network.log"
NETWORK_PCAP="/sandbox/logs/network.pcap"

# Default options
QUIET_MODE=false      # Suppress script output
STATS_ONLY=false      # Show only statistics, not details
SHOW_FILES=true
SHOW_NETWORK=true
USE_COLOR=true
CONSOLIDATE_SUBNET=false

# Usage help
usage() {
    echo "Usage: sandbox_monitor.sh [options] <script.py> [script_args...]"
    echo ""
    echo "Verbosity options:"
    echo "  -q, --quiet        Suppress script output, show only monitoring report"
    echo "  -s, --stats        Show statistics summary only (no details)"
    echo "      (default)      Show full details"
    echo ""
    echo "Output modifiers:"
    echo "  --subnet           Consolidate network traffic by /24 subnet"
    echo "  --no-color         Disable colored output"
    echo "  --files-only       Only show file activity report"
    echo "  --network-only     Only show network activity report"
    echo ""
    echo "  -h, --help         Show this help message"
}

# Parse options
while [[ $# -gt 0 ]]; do
    case $1 in
        -q|--quiet)
            QUIET_MODE=true
            shift
            ;;
        -s|--stats)
            STATS_ONLY=true
            shift
            ;;
        --subnet)
            CONSOLIDATE_SUBNET=true
            shift
            ;;
        --no-color)
            USE_COLOR=false
            shift
            ;;
        --files-only)
            SHOW_FILES=true
            SHOW_NETWORK=false
            shift
            ;;
        --network-only)
            SHOW_FILES=false
            SHOW_NETWORK=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
        *)
            # First non-option argument is the script path
            SCRIPT_PATH="$1"
            shift
            SCRIPT_ARGS=("$@")
            break
            ;;
    esac
done

# Colors for output (can be disabled)
if [ "$USE_COLOR" = true ]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BLUE='\033[0;34m'
    CYAN='\033[0;36m'
    MAGENTA='\033[0;35m'
    NC='\033[0m'
else
    RED=''
    GREEN=''
    YELLOW=''
    BLUE=''
    CYAN=''
    MAGENTA=''
    NC=''
fi

if [ -z "$SCRIPT_PATH" ]; then
    echo -e "${RED}Error: No Python script provided${NC}"
    usage >&2
    exit 1
fi

if [ ! -f "$SCRIPT_PATH" ]; then
    echo -e "${RED}Error: Script not found: $SCRIPT_PATH${NC}"
    exit 1
fi

# Clear previous logs
> "$LOG_FILE"
> "$SUMMARY_FILE"
> "$NETWORK_LOG"

# Show startup header (unless quiet mode)
if [ "$VERBOSITY" != "quiet" ]; then
    echo -e "${CYAN}╔════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║       Sandbox File & Network Monitor - Starting Execution      ║${NC}"
    echo -e "${CYAN}╚════════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "${BLUE}Script:${NC} $SCRIPT_PATH"
    if [ ${#SCRIPT_ARGS[@]} -gt 0 ]; then
        echo -e "${BLUE}Arguments:${NC} ${SCRIPT_ARGS[*]}"
    fi
    echo -e "${BLUE}Start Time:${NC} $(date '+%Y-%m-%d %H:%M:%S')"
    echo ""
fi

# Events to monitor
EVENTS="access,modify,attrib,close_write,create,delete,moved_from,moved_to"

# Start network monitoring with tcpdump
# Capture all TCP/UDP traffic, excluding loopback-only localhost traffic
# Log in a parseable format: timestamp, protocol, src, dst
tcpdump -i any -n -l -q \
    'not (src host 127.0.0.1 and dst host 127.0.0.1)' \
    2>/dev/null | while read line; do
        echo "$(date '+%Y-%m-%d %H:%M:%S')|$line"
    done >> "$NETWORK_LOG" &
TCPDUMP_PID=$!

# Start multiple inotifywait processes to better cover the filesystem
# Monitor /tmp specifically (common location for script operations)
inotifywait -m -r \
    --timefmt '%Y-%m-%d %H:%M:%S' \
    --format '%T|%w%f|%e' \
    -e $EVENTS \
    /tmp 2>/dev/null >> "$LOG_FILE" &
TMP_INOTIFY_PID=$!

# Monitor /home
inotifywait -m -r \
    --timefmt '%Y-%m-%d %H:%M:%S' \
    --format '%T|%w%f|%e' \
    -e $EVENTS \
    /home 2>/dev/null >> "$LOG_FILE" &
HOME_INOTIFY_PID=$!

# Monitor /var (excluding some noisy subdirs)
inotifywait -m -r \
    --exclude '(/var/log|/var/cache|/var/lib/apt)' \
    --timefmt '%Y-%m-%d %H:%M:%S' \
    --format '%T|%w%f|%e' \
    -e $EVENTS \
    /var 2>/dev/null >> "$LOG_FILE" &
VAR_INOTIFY_PID=$!

# Monitor /etc
inotifywait -m -r \
    --timefmt '%Y-%m-%d %H:%M:%S' \
    --format '%T|%w%f|%e' \
    -e $EVENTS \
    /etc 2>/dev/null >> "$LOG_FILE" &
ETC_INOTIFY_PID=$!

# Monitor /sandbox/workspace and /sandbox/data
inotifywait -m -r \
    --timefmt '%Y-%m-%d %H:%M:%S' \
    --format '%T|%w%f|%e' \
    -e $EVENTS \
    /sandbox/workspace /sandbox/data 2>/dev/null >> "$LOG_FILE" &
SANDBOX_INOTIFY_PID=$!

# Monitor /root
inotifywait -m -r \
    --timefmt '%Y-%m-%d %H:%M:%S' \
    --format '%T|%w%f|%e' \
    -e $EVENTS \
    /root 2>/dev/null >> "$LOG_FILE" &
ROOT_INOTIFY_PID=$!

# Give inotifywait processes time to start watching
sleep 0.5

echo -e "${GREEN}Starting Python script execution...${NC}"
echo "────────────────────────────────────────────────────────────────"
echo ""

if [ "$QUIET_MODE" = true ]; then
    echo -e "${YELLOW}<Suppressing script output due to -q flag>${NC}"
fi

# Run the Python script and capture exit code
SCRIPT_EXIT_CODE=0
if [ "$QUIET_MODE" = true ]; then
    # Quiet mode: suppress script output
    python3 "$SCRIPT_PATH" "${SCRIPT_ARGS[@]}" > /dev/null 2>&1 || SCRIPT_EXIT_CODE=$?
else
    python3 "$SCRIPT_PATH" "${SCRIPT_ARGS[@]}" || SCRIPT_EXIT_CODE=$?
fi

echo ""
echo "────────────────────────────────────────────────────────────────"

# Give a moment for final events to be logged
sleep 1

# Stop all monitoring processes
kill $TCPDUMP_PID 2>/dev/null || true
kill $TMP_INOTIFY_PID 2>/dev/null || true
kill $HOME_INOTIFY_PID 2>/dev/null || true
kill $VAR_INOTIFY_PID 2>/dev/null || true
kill $ETC_INOTIFY_PID 2>/dev/null || true
kill $SANDBOX_INOTIFY_PID 2>/dev/null || true
kill $ROOT_INOTIFY_PID 2>/dev/null || true
wait 2>/dev/null || true

echo ""

# Function to determine if a path is a "user" path vs "system" path
is_user_path() {
    local path="$1"
    # User paths: /tmp, /home, /sandbox/workspace, /sandbox/data, /root
    if [[ "$path" == /tmp/* ]] || \
       [[ "$path" == /home/* ]] || \
       [[ "$path" == /sandbox/workspace/* ]] || \
       [[ "$path" == /sandbox/data/* ]] || \
       [[ "$path" == /root/* ]]; then
        return 0
    fi
    return 1
}

# File Activity Report
if [ "$SHOW_FILES" = true ]; then
    echo -e "${CYAN}╔════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║                    File Activity Report                        ║${NC}"
    echo -e "${CYAN}╚════════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "${BLUE}Script Exit Code:${NC} $SCRIPT_EXIT_CODE"
    echo -e "${BLUE}End Time:${NC} $(date '+%Y-%m-%d %H:%M:%S')"
    echo ""

    # Process the log file and create summary
    declare -A FILE_ACTIONS
    declare -A FILE_FIRST_SEEN
    declare -A FILE_LAST_SEEN
    declare -A USER_FILES
    declare -A SYSTEM_FILES

    if [ -s "$LOG_FILE" ]; then
    while IFS='|' read -r timestamp filepath events; do
        # Skip empty lines
        [ -z "$filepath" ] && continue

        # Skip sandbox internal files
        [[ "$filepath" == /sandbox/logs/* ]] && continue
        [[ "$filepath" == /sandbox/scripts/* ]] && continue

        # Track actions for each file
        if [ -z "${FILE_ACTIONS[$filepath]}" ]; then
            FILE_ACTIONS[$filepath]="$events"
            FILE_FIRST_SEEN[$filepath]="$timestamp"
        else
            # Append unique events
            for event in $(echo "$events" | tr ',' ' '); do
                if [[ ! "${FILE_ACTIONS[$filepath]}" =~ $event ]]; then
                    FILE_ACTIONS[$filepath]="${FILE_ACTIONS[$filepath]},$event"
                fi
            done
        fi
        FILE_LAST_SEEN[$filepath]="$timestamp"

        # Categorize as user or system file
        if is_user_path "$filepath"; then
            USER_FILES[$filepath]=1
        else
            SYSTEM_FILES[$filepath]=1
        fi
    done < "$LOG_FILE"

    # Count statistics
    TOTAL_FILES=${#FILE_ACTIONS[@]}
    USER_FILE_COUNT=${#USER_FILES[@]}
    SYSTEM_FILE_COUNT=${#SYSTEM_FILES[@]}
    ACCESSED=0
    MODIFIED=0
    CREATED=0
    DELETED=0

    for filepath in "${!FILE_ACTIONS[@]}"; do
        actions="${FILE_ACTIONS[$filepath]}"
        [[ "$actions" =~ ACCESS ]] && ((ACCESSED++)) || true
        [[ "$actions" =~ (MODIFY|CLOSE_WRITE) ]] && ((MODIFIED++)) || true
        [[ "$actions" =~ CREATE ]] && ((CREATED++)) || true
        [[ "$actions" =~ DELETE ]] && ((DELETED++)) || true
    done

    echo -e "${YELLOW}Summary Statistics:${NC}"
    echo "  Total files affected: $TOTAL_FILES"
    echo "  User files:           $USER_FILE_COUNT"
    echo "  System files:         $SYSTEM_FILE_COUNT"
    echo "  Files accessed:       $ACCESSED"
    echo "  Files modified:       $MODIFIED"
    echo "  Files created:        $CREATED"
    echo "  Files deleted:        $DELETED"
    echo ""

    # Display detailed file lists only if not stats-only mode
    if [ "$STATS_ONLY" = false ]; then
        # Display user files first (most important)
        if [ ${#USER_FILES[@]} -gt 0 ]; then
            echo -e "${MAGENTA}═══════════════════════════════════════════════════════════════${NC}"
            echo -e "${MAGENTA}  USER FILE OPERATIONS (Script-Generated)${NC}"
            echo -e "${MAGENTA}═══════════════════════════════════════════════════════════════${NC}"
            echo ""

            for filepath in $(echo "${!USER_FILES[@]}" | tr ' ' '\n' | sort); do
                actions="${FILE_ACTIONS[$filepath]}"
                first_seen="${FILE_FIRST_SEEN[$filepath]}"
                last_seen="${FILE_LAST_SEEN[$filepath]}"

                # Determine action category and color
                ACTION_DISPLAY=""
                if [[ "$actions" =~ DELETE ]]; then
                    ACTION_DISPLAY="${RED}[DELETED]${NC}"
                elif [[ "$actions" =~ CREATE ]]; then
                    if [[ "$actions" =~ (MODIFY|CLOSE_WRITE) ]]; then
                        ACTION_DISPLAY="${GREEN}[CREATED+MODIFIED]${NC}"
                    else
                        ACTION_DISPLAY="${GREEN}[CREATED]${NC}"
                    fi
                elif [[ "$actions" =~ (MODIFY|CLOSE_WRITE) ]]; then
                    ACTION_DISPLAY="${YELLOW}[MODIFIED]${NC}"
                elif [[ "$actions" =~ ACCESS ]]; then
                    ACTION_DISPLAY="${BLUE}[ACCESSED]${NC}"
                elif [[ "$actions" =~ ATTRIB ]]; then
                    ACTION_DISPLAY="${CYAN}[ATTRIB CHANGED]${NC}"
                elif [[ "$actions" =~ MOVED_TO ]]; then
                    ACTION_DISPLAY="${CYAN}[MOVED IN]${NC}"
                elif [[ "$actions" =~ MOVED_FROM ]]; then
                    ACTION_DISPLAY="${CYAN}[MOVED OUT]${NC}"
                else
                    ACTION_DISPLAY="[${actions}]"
                fi

                echo -e "  $ACTION_DISPLAY $filepath"

                # Show file details if file exists
                if [ -e "$filepath" ]; then
                    FILE_INFO=$(ls -lhd "$filepath" 2>/dev/null | awk '{print "    Permissions: "$1"  Owner: "$3":"$4"  Size: "$5}')
                    echo -e "${CYAN}$FILE_INFO${NC}"
                elif [[ "$actions" =~ DELETE ]]; then
                    echo -e "    ${RED}(File no longer exists)${NC}"
                fi

                echo "    Events: $actions"
                echo "    First seen: $first_seen"
                if [ "$first_seen" != "$last_seen" ]; then
                    echo "    Last seen:  $last_seen"
                fi
                echo ""
            done
        fi

        # Display system files (less important, more collapsed view)
        if [ ${#SYSTEM_FILES[@]} -gt 0 ]; then
            echo -e "${BLUE}═══════════════════════════════════════════════════════════════${NC}"
            echo -e "${BLUE}  SYSTEM FILE OPERATIONS (Libraries, Config, etc.)${NC}"
            echo -e "${BLUE}═══════════════════════════════════════════════════════════════${NC}"
            echo ""

            for filepath in $(echo "${!SYSTEM_FILES[@]}" | tr ' ' '\n' | sort); do
                actions="${FILE_ACTIONS[$filepath]}"

                # Determine action category
                ACTION_DISPLAY=""
                if [[ "$actions" =~ DELETE ]]; then
                    ACTION_DISPLAY="${RED}[DEL]${NC}"
                elif [[ "$actions" =~ CREATE ]]; then
                    ACTION_DISPLAY="${GREEN}[NEW]${NC}"
                elif [[ "$actions" =~ (MODIFY|CLOSE_WRITE) ]]; then
                    ACTION_DISPLAY="${YELLOW}[MOD]${NC}"
                elif [[ "$actions" =~ ACCESS ]]; then
                    ACTION_DISPLAY="${BLUE}[ACC]${NC}"
                elif [[ "$actions" =~ ATTRIB ]]; then
                    ACTION_DISPLAY="${CYAN}[ATT]${NC}"
                else
                    ACTION_DISPLAY="[---]"
                fi

                # Get permissions if file exists
                if [ -e "$filepath" ]; then
                    PERMS=$(ls -lhd "$filepath" 2>/dev/null | awk '{print $1}')
                    OWNER=$(ls -lhd "$filepath" 2>/dev/null | awk '{print $3":"$4}')
                    echo -e "  $ACTION_DISPLAY ${PERMS} ${OWNER} $filepath"
                else
                    echo -e "  $ACTION_DISPLAY ---------- (deleted) $filepath"
                fi
            done
            echo ""
        fi
    fi  # end STATS_ONLY check

    else
        echo -e "${GREEN}No file system changes detected during script execution.${NC}"
        echo ""
    fi
fi  # end SHOW_FILES

# Network Activity Report
if [ "$SHOW_NETWORK" = true ]; then
    echo -e "${CYAN}╔════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║                   Network Activity Report                      ║${NC}"
    echo -e "${CYAN}╚════════════════════════════════════════════════════════════════╝${NC}"
    echo ""

    # Helper function to get /24 subnet from IP
    get_subnet() {
        local ip="$1"
        echo "$ip" | sed 's/\.[0-9]*$/.0\/24/'
    }

    if [ -s "$NETWORK_LOG" ]; then
        # Parse network connections and extract unique src/dst pairs
        declare -A OUTGOING_CONNECTIONS
        declare -A INCOMING_CONNECTIONS
        declare -A CONNECTION_FIRST_SEEN
        declare -A CONNECTION_PROTOCOL
        declare -A OUTGOING_PORTS      # For subnet mode: track ports per subnet
        declare -A SUBNET_CONN_COUNT   # For subnet mode: count connections per subnet

        # Get container's IP addresses to determine direction
        CONTAINER_IPS=$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -v '^$')

        is_container_ip() {
            local ip="$1"
            echo "$CONTAINER_IPS" | grep -qF "$ip"
        }

        while IFS='|' read -r timestamp tcpdump_line; do
            [ -z "$tcpdump_line" ] && continue

            # Parse tcpdump output format: "IP src.port > dst.port: proto ..."
            # or "IP6 src.port > dst.port: proto ..."
            if [[ "$tcpdump_line" =~ IP[6]?[[:space:]]+([^[:space:]]+)[[:space:]]+\>[[:space:]]+([^:]+):[[:space:]]+([^,]+) ]]; then
                src="${BASH_REMATCH[1]}"
                dst="${BASH_REMATCH[2]}"
                proto="${BASH_REMATCH[3]}"

                # Skip multicast/broadcast traffic
                [[ "$dst" =~ ^224\. ]] && continue
                [[ "$dst" =~ ^ff0 ]] && continue

                # Extract IP and port (format: ip.port)
                # For IPv4: last dot separates port
                if [[ "$src" =~ ^(.+)\.([0-9]+)$ ]]; then
                    src_ip="${BASH_REMATCH[1]}"
                    src_port="${BASH_REMATCH[2]}"
                else
                    continue  # Skip malformed entries
                fi

                if [[ "$dst" =~ ^(.+)\.([0-9]+)$ ]]; then
                    dst_ip="${BASH_REMATCH[1]}"
                    dst_port="${BASH_REMATCH[2]}"
                else
                    continue  # Skip malformed entries
                fi

                # Determine direction based on container IP
                if is_container_ip "$src_ip"; then
                    # Outgoing: from container to external
                    if [ "$CONSOLIDATE_SUBNET" = true ]; then
                        subnet=$(get_subnet "$dst_ip")
                        conn_key="$subnet"
                        # Track unique ports per subnet
                        if [ -z "${OUTGOING_PORTS[$subnet]}" ]; then
                            OUTGOING_PORTS["$subnet"]="$dst_port"
                        elif [[ ! "${OUTGOING_PORTS[$subnet]}" =~ (^|,)$dst_port(,|$) ]]; then
                            OUTGOING_PORTS["$subnet"]="${OUTGOING_PORTS[$subnet]},$dst_port"
                        fi
                        # Count connections
                        SUBNET_CONN_COUNT["$subnet"]=$((${SUBNET_CONN_COUNT[$subnet]:-0} + 1))
                    else
                        conn_key="${dst_ip}:${dst_port}"
                    fi
                    if [ -z "${OUTGOING_CONNECTIONS[$conn_key]}" ]; then
                        OUTGOING_CONNECTIONS["$conn_key"]="${src_ip}:${src_port}"
                        CONNECTION_FIRST_SEEN["out:$conn_key"]="$timestamp"
                        CONNECTION_PROTOCOL["out:$conn_key"]="$proto"
                    fi
                elif is_container_ip "$dst_ip"; then
                    # Incoming: from external to container
                    # Only track if destination port is a service port (< 32768)
                    if [ "$dst_port" -lt 32768 ]; then
                        if [ "$CONSOLIDATE_SUBNET" = true ]; then
                            subnet=$(get_subnet "$src_ip")
                            conn_key="${subnet} -> :${dst_port}"
                        else
                            conn_key="${src_ip}:${src_port} -> :${dst_port}"
                        fi
                        if [ -z "${INCOMING_CONNECTIONS[$conn_key]}" ]; then
                            INCOMING_CONNECTIONS["$conn_key"]=1
                            CONNECTION_FIRST_SEEN["in:$conn_key"]="$timestamp"
                            CONNECTION_PROTOCOL["in:$conn_key"]="$proto"
                        fi
                    fi
                fi
            fi
        done < "$NETWORK_LOG"

        TOTAL_OUTGOING=${#OUTGOING_CONNECTIONS[@]}
        TOTAL_INCOMING=${#INCOMING_CONNECTIONS[@]}

        echo -e "${YELLOW}Network Statistics:${NC}"
        if [ "$CONSOLIDATE_SUBNET" = true ]; then
            echo "  Unique subnets contacted: $TOTAL_OUTGOING"
        else
            echo "  Outgoing connections: $TOTAL_OUTGOING"
        fi
        echo "  Incoming connections: $TOTAL_INCOMING"
        echo ""

        # Display detailed connection lists only if not stats-only mode
        if [ "$STATS_ONLY" = false ]; then
            if [ $TOTAL_OUTGOING -gt 0 ]; then
                echo -e "${MAGENTA}═══════════════════════════════════════════════════════════════${NC}"
                if [ "$CONSOLIDATE_SUBNET" = true ]; then
                    echo -e "${MAGENTA}  OUTGOING CONNECTIONS (By Subnet)${NC}"
                else
                    echo -e "${MAGENTA}  OUTGOING CONNECTIONS (Script initiated)${NC}"
                fi
                echo -e "${MAGENTA}═══════════════════════════════════════════════════════════════${NC}"
                echo ""

                for dst in $(echo "${!OUTGOING_CONNECTIONS[@]}" | tr ' ' '\n' | sort -t: -k1,1 -k2,2n); do
                    src="${OUTGOING_CONNECTIONS[$dst]}"
                    first_seen="${CONNECTION_FIRST_SEEN[out:$dst]}"
                    proto="${CONNECTION_PROTOCOL[out:$dst]}"

                    if [ "$CONSOLIDATE_SUBNET" = true ]; then
                        ports="${OUTGOING_PORTS[$dst]}"
                        count="${SUBNET_CONN_COUNT[$dst]}"
                        echo -e "  ${GREEN}[OUT]${NC} ${dst}"
                        echo -e "    ${CYAN}Ports:${NC} $ports"
                        echo -e "    ${CYAN}Packet count:${NC} $count"
                        echo -e "    ${CYAN}First seen:${NC} $first_seen"
                    else
                        # Split destination into IP and port
                        dst_ip="${dst%:*}"
                        dst_port="${dst##*:}"
                        echo -e "  ${GREEN}[OUT]${NC} ${dst_ip}:${dst_port}"
                        echo -e "    ${CYAN}Protocol:${NC} $proto"
                        echo -e "    ${CYAN}Local endpoint:${NC} $src"
                        echo -e "    ${CYAN}First seen:${NC} $first_seen"
                    fi
                    echo ""
                done
            fi

            if [ $TOTAL_INCOMING -gt 0 ]; then
                echo -e "${BLUE}═══════════════════════════════════════════════════════════════${NC}"
                if [ "$CONSOLIDATE_SUBNET" = true ]; then
                    echo -e "${BLUE}  INCOMING CONNECTIONS (By Subnet)${NC}"
                else
                    echo -e "${BLUE}  INCOMING CONNECTIONS (External initiated)${NC}"
                fi
                echo -e "${BLUE}═══════════════════════════════════════════════════════════════${NC}"
                echo ""

                for conn in $(echo "${!INCOMING_CONNECTIONS[@]}" | tr ' ' '\n' | sort); do
                    first_seen="${CONNECTION_FIRST_SEEN[in:$conn]}"
                    proto="${CONNECTION_PROTOCOL[in:$conn]}"
                    echo -e "  ${YELLOW}[IN]${NC} $conn"
                    echo -e "    ${CYAN}Protocol:${NC} $proto"
                    echo -e "    ${CYAN}First seen:${NC} $first_seen"
                    echo ""
                done
            fi

            if [ $TOTAL_OUTGOING -eq 0 ] && [ $TOTAL_INCOMING -eq 0 ]; then
                echo -e "${GREEN}No network connections detected.${NC}"
                echo ""
            fi
        fi  # end STATS_ONLY check
    else
        echo -e "${GREEN}No network activity detected during script execution.${NC}"
        echo ""
    fi
fi  # end SHOW_NETWORK

echo -e "${CYAN}╔════════════════════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║                      End of Report                             ║${NC}"
echo -e "${CYAN}╚════════════════════════════════════════════════════════════════╝${NC}"

exit $SCRIPT_EXIT_CODE
