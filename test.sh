#!/bin/sh
# Runs the networking and history tests.
set -e
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 Sources/Store.swift Sources/Wire.swift Sources/Node.swift Tests/main.swift -o build/tests
./build/tests
