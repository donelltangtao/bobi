#!/usr/bin/env bash
set -e
echo "Running VoiceActionRunner tests…"
swiftc -o /tmp/voice-runner-tests \
  tests/VoiceTestStubs.swift \
  tests/PillFixture.swift \
  Bobi/Sources/App/Voice/VoiceIntent.swift \
  Bobi/Sources/App/Voice/IntentParser.swift \
  Bobi/Sources/App/Voice/VoiceQuery.swift \
  Bobi/Sources/App/Voice/EntityResolver.swift \
  Bobi/Sources/App/Voice/VoiceActionRunner.swift \
  tests/VoiceActionRunnerTests.swift
/tmp/voice-runner-tests
