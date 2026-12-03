#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT=/tmp/conversation-context-tests
echo "=== ConversationContext tests ==="
swiftc -swift-version 6 -strict-concurrency=complete \
    "$ROOT/tests/VoiceTestStubs.swift" \
    "$ROOT/tests/PillFixture.swift" \
    "$ROOT/Bobi/Sources/App/Voice/VoiceIntent.swift" \
    "$ROOT/Bobi/Sources/App/Voice/IntentParser.swift" \
    "$ROOT/Bobi/Sources/App/Voice/VoiceQuery.swift" \
    "$ROOT/Bobi/Sources/App/Voice/EntityResolver.swift" \
    "$ROOT/Bobi/Sources/App/Voice/ConversationContext.swift" \
    "$ROOT/tests/ConversationContextTests.swift" \
    -o "$OUT"
"$OUT"
