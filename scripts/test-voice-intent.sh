#!/usr/bin/env bash
set -e
echo "Running IntentParser tests…"
swiftc -o /tmp/voice-intent-tests \
  tests/VoiceTestStubs.swift \
  tests/PillFixture.swift \
  Bobi/Sources/App/Voice/VoiceIntent.swift \
  Bobi/Sources/App/Voice/EntityResolver.swift \
  Bobi/Sources/App/Voice/IntentParser.swift \
  Bobi/Sources/App/Voice/VoiceQuery.swift \
  tests/IntentParserTests.swift
/tmp/voice-intent-tests
