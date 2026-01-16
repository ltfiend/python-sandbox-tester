#!/bin/bash
#
# Convenience script to run dnsviz-tui in the sandbox
# Usage: ./sandbox_dnsviz.sh [sandbox_options]
#
# Examples:
#   ./sandbox_dnsviz.sh                    # Run with full monitoring
#   ./sandbox_dnsviz.sh -s                 # Stats only
#   ./sandbox_dnsviz.sh --network-only     # Network monitoring only
#   ./sandbox_dnsviz.sh -q                 # Quiet mode (no script output)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DNSVIZ_SRC="/home/peter/Git/dnsviz-tui/src"

# Check if dnsviz-tui source exists
if [ ! -d "$DNSVIZ_SRC" ]; then
    echo "Error: dnsviz-tui source not found at $DNSVIZ_SRC"
    echo "Please update DNSVIZ_SRC in this script to point to your dnsviz-tui/src directory"
    exit 1
fi

# Check if the module exists
if [ ! -d "$DNSVIZ_SRC/dnsviz_tui" ]; then
    echo "Error: dnsviz_tui module not found in $DNSVIZ_SRC"
    exit 1
fi

echo "Running dnsviz-tui in sandbox..."
echo "Source: $DNSVIZ_SRC"
echo ""

# Run the sandbox with the wrapper script
exec "$SCRIPT_DIR/run_sandbox.sh" -d "$DNSVIZ_SRC" "$@" "$SCRIPT_DIR/run_dnsviz_tui.py"
