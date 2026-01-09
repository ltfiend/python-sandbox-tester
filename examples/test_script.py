#!/usr/bin/env python3
"""
Sample test script to demonstrate sandbox file monitoring.
This script performs various file operations that will be tracked.
"""

import os
import tempfile

def main():
    print("Starting file operation tests...")

    # Create a new file
    test_file = "/tmp/sandbox_test_file.txt"
    print(f"\n1. Creating file: {test_file}")
    with open(test_file, "w") as f:
        f.write("Hello, sandbox!\n")

    # Read the file
    print(f"2. Reading file: {test_file}")
    with open(test_file, "r") as f:
        content = f.read()
        print(f"   Content: {content.strip()}")

    # Modify the file
    print(f"3. Modifying file: {test_file}")
    with open(test_file, "a") as f:
        f.write("This line was appended.\n")

    # Create a directory and file inside it
    test_dir = "/tmp/sandbox_test_dir"
    print(f"\n4. Creating directory: {test_dir}")
    os.makedirs(test_dir, exist_ok=True)

    nested_file = os.path.join(test_dir, "nested_file.txt")
    print(f"5. Creating nested file: {nested_file}")
    with open(nested_file, "w") as f:
        f.write("Nested content\n")

    # Change file permissions
    print(f"6. Changing permissions on: {nested_file}")
    os.chmod(nested_file, 0o644)

    # Read an existing system file
    print("\n7. Reading /etc/hostname")
    try:
        with open("/etc/hostname", "r") as f:
            hostname = f.read().strip()
            print(f"   Hostname: {hostname}")
    except Exception as e:
        print(f"   Could not read: {e}")

    # Delete a file
    print(f"\n8. Deleting file: {test_file}")
    os.remove(test_file)

    # Create a temporary file using tempfile
    print("\n9. Creating temporary file using tempfile module")
    with tempfile.NamedTemporaryFile(mode='w', suffix='.tmp', delete=False) as tf:
        tf.write("Temporary content\n")
        temp_path = tf.name
        print(f"   Created: {temp_path}")

    # Clean up temp file
    print(f"10. Cleaning up: {temp_path}")
    os.remove(temp_path)

    print("\nFile operation tests completed!")

if __name__ == "__main__":
    main()
