#!/bin/bash

# Sandbox Monitor Script
# Monitors filesystem changes during Python script execution

set -e

SCRIPT_PATH="$1"
shift
SCRIPT_ARGS=("$@")
LOG_FILE="/sandbox/logs/events.log"
SUMMARY_FILE="/sandbox/logs/summary.log"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
NC='\033[0m' # No Color

if [ -z "$SCRIPT_PATH" ]; then
    echo -e "${RED}Error: No Python script provided${NC}"
    echo "Usage: docker run <image> /path/to/script.py [args...]"
    exit 1
fi

if [ ! -f "$SCRIPT_PATH" ]; then
    echo -e "${RED}Error: Script not found: $SCRIPT_PATH${NC}"
    exit 1
fi

# Clear previous logs
> "$LOG_FILE"
> "$SUMMARY_FILE"

echo -e "${CYAN}╔════════════════════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║           Sandbox File Monitor - Starting Execution            ║${NC}"
echo -e "${CYAN}╚════════════════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${BLUE}Script:${NC} $SCRIPT_PATH"
if [ ${#SCRIPT_ARGS[@]} -gt 0 ]; then
    echo -e "${BLUE}Arguments:${NC} ${SCRIPT_ARGS[*]}"
fi
echo -e "${BLUE}Start Time:${NC} $(date '+%Y-%m-%d %H:%M:%S')"
echo ""

# Events to monitor
EVENTS="access,modify,attrib,close_write,create,delete,moved_from,moved_to"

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

# Run the Python script and capture exit code
SCRIPT_EXIT_CODE=0
python3 "$SCRIPT_PATH" "${SCRIPT_ARGS[@]}" || SCRIPT_EXIT_CODE=$?

echo ""
echo "────────────────────────────────────────────────────────────────"

# Give a moment for final events to be logged
sleep 1

# Stop all inotifywait processes
kill $TMP_INOTIFY_PID 2>/dev/null || true
kill $HOME_INOTIFY_PID 2>/dev/null || true
kill $VAR_INOTIFY_PID 2>/dev/null || true
kill $ETC_INOTIFY_PID 2>/dev/null || true
kill $SANDBOX_INOTIFY_PID 2>/dev/null || true
kill $ROOT_INOTIFY_PID 2>/dev/null || true
wait 2>/dev/null || true

echo ""
echo -e "${CYAN}╔════════════════════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║                    File Activity Report                        ║${NC}"
echo -e "${CYAN}╚════════════════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${BLUE}Script Exit Code:${NC} $SCRIPT_EXIT_CODE"
echo -e "${BLUE}End Time:${NC} $(date '+%Y-%m-%d %H:%M:%S')"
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

else
    echo -e "${GREEN}No file system changes detected during script execution.${NC}"
    echo ""
fi

echo -e "${CYAN}╔════════════════════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║                      End of Report                             ║${NC}"
echo -e "${CYAN}╚════════════════════════════════════════════════════════════════╝${NC}"

exit $SCRIPT_EXIT_CODE
