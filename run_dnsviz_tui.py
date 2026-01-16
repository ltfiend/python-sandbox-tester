#!/usr/bin/env python3
"""
Wrapper script to run dnsviz-tui module in the sandbox.

This script:
1. Installs required dependencies
2. Adds the mounted source directory to PYTHONPATH
3. Runs the dnsviz_tui module

Mount the dnsviz-tui/src directory to /sandbox/data before running:
    ./run_sandbox.sh -d /path/to/dnsviz-tui/src run_dnsviz_tui.py
"""

import subprocess
import sys
import os


def install_dependencies():
    """Install required packages."""
    deps = ["textual>=0.50.0", "dnspython>=2.6.0", "rich>=13.0.0"]
    print(f"Installing dependencies: {', '.join(deps)}")
    subprocess.check_call(
        [sys.executable, "-m", "pip", "install", "--quiet"] + deps,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.STDOUT,
    )
    print("Dependencies installed successfully.\n")


def main():
    # Check if the source is mounted
    src_path = "/sandbox/data"
    module_path = os.path.join(src_path, "dnsviz_tui")

    if not os.path.exists(module_path):
        print(f"Error: dnsviz_tui module not found at {module_path}")
        print("\nMake sure to mount the dnsviz-tui/src directory:")
        print("  ./run_sandbox.sh -d /path/to/dnsviz-tui/src run_dnsviz_tui.py")
        sys.exit(1)

    # Install dependencies
    install_dependencies()

    # Add the src directory to Python path
    sys.path.insert(0, src_path)
    os.environ["PYTHONPATH"] = src_path + ":" + os.environ.get("PYTHONPATH", "")

    # Import and run the module
    print("Starting dnsviz-tui...")
    print("=" * 60)

    # Run as module using subprocess to get clean environment
    result = subprocess.run(
        [sys.executable, "-m", "dnsviz_tui"] + sys.argv[1:],
        env={**os.environ, "PYTHONPATH": src_path},
    )

    sys.exit(result.returncode)


if __name__ == "__main__":
    main()
