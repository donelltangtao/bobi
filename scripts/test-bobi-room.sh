#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/bobi-bobi-room.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete \
    Bobi/Sources/App/BobiRoom.swift Bobi/Sources/App/GitHubPulse.swift \
    tests/BobiRoomTests.swift -o "$TEST_DIR/bobi-room-tests"
"$TEST_DIR/bobi-room-tests"
