#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/bobi-desktop.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc Bobi/Sources/App/DesktopBobiLogic.swift \
    tests/DesktopBobiTests.swift -o "$TEST_DIR/desktop-bobi-tests"
"$TEST_DIR/desktop-bobi-tests"
