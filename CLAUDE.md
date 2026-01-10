# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Python sandbox system that monitors and reports all file and network operations performed by a Python script. Uses Docker for isolation, inotify for real-time filesystem event tracking, and tcpdump for network connection monitoring.

## Build Commands

```bash
# Build the Docker image
docker build -t python-sandbox-monitor .

# Or use the runner script (auto-builds if needed)
./run_sandbox.sh examples/test_script.py --build
```

## Running the Sandbox

```bash
# Basic usage (full report)
./run_sandbox.sh <script.py>

# Pass arguments to the Python script (use -- to separate)
./run_sandbox.sh script.py -- --input data.txt --verbose
./run_sandbox.sh script.py -- arg1 arg2 arg3

# With additional data directory mounted at /sandbox/data
./run_sandbox.sh -d ./data script.py -- --config /sandbox/data/config.json

# Use custom mounts config file
./run_sandbox.sh -m custom_mounts.cfg script.py

# Ignore mounts.cfg even if it exists
./run_sandbox.sh -M script.py

# Force rebuild
./run_sandbox.sh --build script.py
```

## Report Verbosity Options

```bash
# Quiet mode - suppress script output, show only monitoring report
./run_sandbox.sh -q script.py

# Stats only - show statistics summary without detailed listings
./run_sandbox.sh -s script.py

# Network traffic consolidated by /24 subnet
./run_sandbox.sh --subnet script.py

# Disable colored output (useful for logging)
./run_sandbox.sh --no-color script.py

# Show only file activity report
./run_sandbox.sh --files-only script.py

# Show only network activity report
./run_sandbox.sh --network-only script.py

# Combine options: network stats only, by subnet
./run_sandbox.sh --network-only -s --subnet script.py
```

## Mounts Configuration

Create a `mounts.cfg` file to automatically mount directories/files into the container. The file is loaded automatically if present in the project root.

Format: `<local_path>:<container_path>[:<options>]`

```
# Example mounts.cfg
./data:/sandbox/data:ro
./inputs:/sandbox/inputs:ro
./outputs:/sandbox/outputs:rw
/etc/myapp/config.json:/sandbox/config/config.json:ro
```

Options: `ro` (read-only), `rw` (read-write, default). Paths can be relative to the config file or absolute.

## Architecture

- **Dockerfile**: Extends `registry.devries.tv/dns-jupyter`, adds inotify-tools and tcpdump
- **sandbox_monitor.sh**: Entrypoint that starts inotifywait watchers and tcpdump network capture before executing the Python script, then generates file and network activity reports
- **run_sandbox.sh**: Host-side wrapper that builds image and runs container with proper mounts and capabilities (SYS_PTRACE, NET_RAW); handles TTY detection automatically

## File Monitoring Details

Tracked events: access, modify, attrib, close_write, create, delete, moved_from, moved_to

Output separates "User Files" (/tmp, /home, /sandbox/workspace, /sandbox/data, /root) from "System Files" for clarity. User files show full details including permissions, ownership, timestamps. System files show condensed one-line format.

## Network Monitoring Details

Uses tcpdump to capture all network traffic during script execution. Reports:
- **Outgoing connections**: Connections initiated by the script (destination IP:port, protocol, local endpoint, timestamp)
- **Incoming connections**: External connections to the container (source IP:port, destination port, protocol)

Filters out localhost-only traffic and multicast/broadcast. Requires NET_RAW capability (added automatically by run_sandbox.sh).

## Why inotify vs AIDE

Uses inotifywait rather than AIDE because:
- Real-time event capture during execution vs post-hoc comparison
- Tracks access events, not just modifications
- No database initialization overhead
- More suitable for single script execution in ephemeral containers
