#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/bobi-question-queue.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc Bobi/Sources/App/QuestionQueue.swift Bobi/Sources/App/AskQuestion.swift \
    tests/QuestionQueueTests.swift -o "$TEST_DIR/question-queue-tests"
"$TEST_DIR/question-queue-tests"
