#!/usr/bin/env bash
set -e
echo "Running EntityResolver tests…"
swiftc -o /tmp/voice-entity-tests \
  tests/VoiceTestStubs.swift \
  tests/PillFixture.swift \
  Bobi/Sources/App/Voice/VoiceIntent.swift \
  Bobi/Sources/App/Voice/IntentParser.swift \
  Bobi/Sources/App/Voice/VoiceQuery.swift \
  Bobi/Sources/App/Voice/EntityResolver.swift \
  tests/EntityResolverTests.swift
/tmp/voice-entity-tests
