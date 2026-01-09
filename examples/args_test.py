#!/usr/bin/env python3
"""
Test script that accepts command line arguments.
"""

import argparse
import os

def main():
    parser = argparse.ArgumentParser(description='Test script with arguments')
    parser.add_argument('-o', '--output', help='Output file path')
    parser.add_argument('-v', '--verbose', action='store_true', help='Verbose output')
    parser.add_argument('--count', type=int, default=1, help='Number of lines to write')
    parser.add_argument('input_file', nargs='?', help='Optional input file')

    args = parser.parse_args()

    print(f"Arguments received:")
    print(f"  Output: {args.output}")
    print(f"  Verbose: {args.verbose}")
    print(f"  Count: {args.count}")
    print(f"  Input: {args.input_file}")
    print()

    # If input file provided, try to read it
    if args.input_file:
        if os.path.exists(args.input_file):
            print(f"Reading from {args.input_file}:")
            with open(args.input_file, 'r') as f:
                print(f.read())
        else:
            print(f"Input file not found: {args.input_file}")

    # If output file provided, write to it
    if args.output:
        print(f"Writing {args.count} line(s) to {args.output}")
        with open(args.output, 'w') as f:
            for i in range(args.count):
                f.write(f"Line {i+1}: Hello from sandbox!\n")
                if args.verbose:
                    print(f"  Wrote line {i+1}")
        print(f"Done writing to {args.output}")

    print("\nScript completed successfully!")

if __name__ == "__main__":
    main()
