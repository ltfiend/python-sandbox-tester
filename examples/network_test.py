#!/usr/bin/env python3
"""
Network Test Script
Tests outgoing network connections for sandbox network monitoring.
"""

import socket
import urllib.request
import ssl

def test_dns_lookup():
    """Test DNS resolution"""
    print("Testing DNS lookup for google.com...")
    try:
        ip = socket.gethostbyname("google.com")
        print(f"  Resolved google.com to {ip}")
    except socket.gaierror as e:
        print(f"  DNS lookup failed: {e}")

def test_http_request():
    """Test HTTP request"""
    print("\nTesting HTTP request to httpbin.org...")
    try:
        ctx = ssl.create_default_context()
        with urllib.request.urlopen("https://httpbin.org/ip", timeout=5, context=ctx) as response:
            data = response.read().decode('utf-8')
            print(f"  Response: {data.strip()}")
    except Exception as e:
        print(f"  HTTP request failed: {e}")

def test_raw_socket():
    """Test raw TCP socket connection"""
    print("\nTesting TCP socket to example.com:80...")
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.settimeout(5)
        sock.connect(("example.com", 80))
        sock.send(b"HEAD / HTTP/1.1\r\nHost: example.com\r\n\r\n")
        response = sock.recv(100)
        print(f"  Response: {response[:50]}...")
        sock.close()
    except Exception as e:
        print(f"  Socket connection failed: {e}")

if __name__ == "__main__":
    print("=" * 60)
    print("Network Connection Test Script")
    print("=" * 60)

    test_dns_lookup()
    test_http_request()
    test_raw_socket()

    print("\n" + "=" * 60)
    print("Network tests completed")
    print("=" * 60)
