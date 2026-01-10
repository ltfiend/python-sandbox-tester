#!/bin/bash

# Sandbox Runner Script
# Runs a Python script in an isolated Docker container with file monitoring

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_NAME="python-sandbox-monitor"
DEFAULT_MOUNTS_CFG="$SCRIPT_DIR/mounts.cfg"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

usage() {
    echo "Usage: $0 [options] <python_script.py> [-- script_args...]"
    echo ""
    echo "Mount options:"
    echo "  -d, --dir <directory>   Mount additional directory into /sandbox/data"
    echo "  -m, --mounts <file>     Specify mounts config file (default: mounts.cfg)"
    echo "  -M, --no-mounts         Ignore mounts.cfg even if it exists"
    echo ""
    echo "Report verbosity:"
    echo "  -q, --quiet             Suppress script output, show only monitoring report"
    echo "  -s, --stats             Show statistics summary only (no details)"
    echo "      (default)           Show full details"
    echo ""
    echo "Report modifiers:"
    echo "  --subnet                Consolidate network traffic by /24 subnet"
    echo "  --no-color              Disable colored output"
    echo "  --files-only            Only show file activity report"
    echo "  --network-only          Only show network activity report"
    echo ""
    echo "Other options:"
    echo "  -b, --build             Force rebuild of Docker image"
    echo "  -h, --help              Show this help message"
    echo ""
    echo "Mounts config file format (one mount per line):"
    echo "  <local_path>:<container_path>[:<options>]"
    echo "  Options: ro (read-only), rw (read-write, default)"
    echo "  Lines starting with # are comments"
    echo ""
    echo "Examples:"
    echo "  $0 script.py                        # Full report"
    echo "  $0 -s script.py                     # Stats only"
    echo "  $0 -q script.py                     # Quiet mode (script output only)"
    echo "  $0 --subnet script.py               # Network by subnet"
    echo "  $0 --network-only -s script.py      # Network stats only"
    echo "  $0 script.py -- --input data.txt    # Pass args to script"
    echo "  $0 -d ./data script.py              # Mount data directory"
}

# Parse a mounts config file and add to DOCKER_ARGS
parse_mounts_config() {
    local config_file="$1"
    local config_dir="$(cd "$(dirname "$config_file")" && pwd)"

    while IFS= read -r line || [ -n "$line" ]; do
        # Skip empty lines and comments
        [[ -z "$line" ]] && continue
        [[ "$line" =~ ^[[:space:]]*# ]] && continue

        # Trim whitespace
        line="$(echo "$line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        [[ -z "$line" ]] && continue

        # Parse the mount specification: local:container[:options]
        local local_path container_path options
        IFS=':' read -r local_path container_path options <<< "$line"

        if [ -z "$local_path" ] || [ -z "$container_path" ]; then
            echo -e "${YELLOW}Warning: Invalid mount spec (skipping): $line${NC}" >&2
            continue
        fi

        # Resolve relative paths relative to config file location
        if [[ "$local_path" != /* ]]; then
            local_path="$config_dir/$local_path"
        fi

        # Resolve to absolute path
        if [ -e "$local_path" ]; then
            local_path="$(cd "$(dirname "$local_path")" && pwd)/$(basename "$local_path")"
        else
            echo -e "${YELLOW}Warning: Mount source does not exist (skipping): $local_path${NC}" >&2
            continue
        fi

        # Build mount string
        local mount_str="$local_path:$container_path"
        if [ -n "$options" ]; then
            mount_str="$mount_str:$options"
        fi

        DOCKER_ARGS+=("-v" "$mount_str")
        echo -e "${CYAN}  Mount: $local_path -> $container_path ${options:+($options)}${NC}"
    done < "$config_file"
}

# Parse arguments
PYTHON_SCRIPT=""
EXTRA_DIR=""
MOUNTS_CFG=""
NO_MOUNTS=false
FORCE_BUILD=false
SCRIPT_ARGS=()
MONITOR_ARGS=()  # Arguments to pass to sandbox_monitor.sh

while [[ $# -gt 0 ]]; do
    case $1 in
        -d|--dir)
            EXTRA_DIR="$2"
            shift 2
            ;;
        -m|--mounts)
            MOUNTS_CFG="$2"
            shift 2
            ;;
        -M|--no-mounts)
            NO_MOUNTS=true
            shift
            ;;
        -b|--build)
            FORCE_BUILD=true
            shift
            ;;
        -q|--quiet)
            MONITOR_ARGS+=("--quiet")
            shift
            ;;
        -s|--stats)
            MONITOR_ARGS+=("--stats")
            shift
            ;;
        --subnet)
            MONITOR_ARGS+=("--subnet")
            shift
            ;;
        --no-color)
            MONITOR_ARGS+=("--no-color")
            shift
            ;;
        --files-only)
            MONITOR_ARGS+=("--files-only")
            shift
            ;;
        --network-only)
            MONITOR_ARGS+=("--network-only")
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --)
            # Everything after -- goes to the Python script
            shift
            SCRIPT_ARGS=("$@")
            break
            ;;
        -*)
            # If we already have a script, this is a script argument
            if [ -n "$PYTHON_SCRIPT" ]; then
                SCRIPT_ARGS=("$@")
                break
            else
                echo -e "${RED}Unknown option: $1${NC}"
                usage
                exit 1
            fi
            ;;
        *)
            if [ -z "$PYTHON_SCRIPT" ]; then
                PYTHON_SCRIPT="$1"
                shift
            else
                # Remaining args go to the script
                SCRIPT_ARGS=("$@")
                break
            fi
            ;;
    esac
done

if [ -z "$PYTHON_SCRIPT" ]; then
    echo -e "${RED}Error: No Python script specified${NC}"
    usage
    exit 1
fi

if [ ! -f "$PYTHON_SCRIPT" ]; then
    echo -e "${RED}Error: Script not found: $PYTHON_SCRIPT${NC}"
    exit 1
fi

# Get absolute path of script
PYTHON_SCRIPT_ABS="$(cd "$(dirname "$PYTHON_SCRIPT")" && pwd)/$(basename "$PYTHON_SCRIPT")"
SCRIPT_BASENAME="$(basename "$PYTHON_SCRIPT")"

# Check if image exists or force rebuild
if [ "$FORCE_BUILD" = true ] || ! docker image inspect "$IMAGE_NAME" &>/dev/null; then
    echo -e "${YELLOW}Building Docker image...${NC}"
    docker build -t "$IMAGE_NAME" "$SCRIPT_DIR"
    echo -e "${GREEN}Image built successfully${NC}"
    echo ""
fi

# Prepare docker run command
DOCKER_ARGS=(
    "run"
    "--rm"
    "--cap-add=SYS_PTRACE"  # Needed for some monitoring capabilities
    "--cap-add=NET_RAW"     # Needed for tcpdump network monitoring
    "-v" "$PYTHON_SCRIPT_ABS:/sandbox/scripts/$SCRIPT_BASENAME:ro"
)

# Add TTY flags only if running interactively
if [ -t 0 ] && [ -t 1 ]; then
    DOCKER_ARGS+=("-it")
fi

# Process mounts from config file
if [ "$NO_MOUNTS" = false ]; then
    # Determine which config file to use
    if [ -n "$MOUNTS_CFG" ]; then
        if [ ! -f "$MOUNTS_CFG" ]; then
            echo -e "${RED}Error: Mounts config file not found: $MOUNTS_CFG${NC}"
            exit 1
        fi
        echo -e "${CYAN}Loading mounts from: $MOUNTS_CFG${NC}"
        parse_mounts_config "$MOUNTS_CFG"
    elif [ -f "$DEFAULT_MOUNTS_CFG" ]; then
        echo -e "${CYAN}Loading mounts from: $DEFAULT_MOUNTS_CFG${NC}"
        parse_mounts_config "$DEFAULT_MOUNTS_CFG"
    fi
fi

# Add extra directory mount if specified via -d
if [ -n "$EXTRA_DIR" ]; then
    EXTRA_DIR_ABS="$(cd "$EXTRA_DIR" && pwd)"
    DOCKER_ARGS+=("-v" "$EXTRA_DIR_ABS:/sandbox/data")
    echo -e "${CYAN}  Mount: $EXTRA_DIR_ABS -> /sandbox/data${NC}"
fi

DOCKER_ARGS+=("$IMAGE_NAME")

# Add monitor arguments (verbosity options) if any
if [ ${#MONITOR_ARGS[@]} -gt 0 ]; then
    DOCKER_ARGS+=("${MONITOR_ARGS[@]}")
fi

# Add the script path
DOCKER_ARGS+=("/sandbox/scripts/$SCRIPT_BASENAME")

# Add script arguments if any
if [ ${#SCRIPT_ARGS[@]} -gt 0 ]; then
    DOCKER_ARGS+=("${SCRIPT_ARGS[@]}")
fi

echo ""

# Run the container
docker "${DOCKER_ARGS[@]}"
