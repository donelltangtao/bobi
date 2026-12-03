#!/usr/bin/env bash
set -e
echo "Running VoiceQuery tests…"
swiftc -o /tmp/voice-query-tests \
  tests/VoiceTestStubs.swift \
  tests/PillFixture.swift \
  Bobi/Sources/App/Voice/VoiceIntent.swift \
  Bobi/Sources/App/Voice/EntityResolver.swift \
  Bobi/Sources/App/Voice/IntentParser.swift \
  Bobi/Sources/App/Voice/VoiceQuery.swift \
  tests/VoiceQueryTests.swift
/tmp/voice-query-tests
