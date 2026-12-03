#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/bobi-agy-permissions.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc Bobi/Sources/App/AgyPermissionRules.swift \
    tests/AgyPermissionRulesTests.swift -o "$TEST_DIR/agy-permissions-tests"
"$TEST_DIR/agy-permissions-tests"
