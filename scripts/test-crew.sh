#!/usr/bin/env bash
# Runs a whole Crew on stand-in agents: tests/CrewTests.swift with tests/crew/mock-agent.mjs.
set -euo pipefail
cd "$(dirname "$0")/.."
NODE="$(command -v node || true)"
[ -n "$NODE" ] || { echo "node is needed for the Crew tests"; exit 1; }
TEST_DIR="$(mktemp -d /tmp/bobi-crew.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete -parse-as-library -o "$TEST_DIR/crew-tests" \
    Bobi/Sources/App/CrewACP.swift Bobi/Sources/App/CrewModels.swift Bobi/Sources/App/CrewBridge.swift \
    Bobi/Sources/App/CrewRuntime.swift tests/CrewTests.swift 2>&1 | grep -v "^$" || true
[ -x "$TEST_DIR/crew-tests" ] || exit 1
"$TEST_DIR/crew-tests" "$PWD" "$TEST_DIR" "$NODE"
