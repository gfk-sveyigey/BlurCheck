#!/bin/bash
# Explicit invocation only. Writes local xcresult; uploads no artifacts.
set -euo pipefail
mkdir -p build
python3 scripts/validate_project.py
xcrun simctl list devices available --json > build/simulators.json
BLURCHECK_SIMULATOR_ID=$(python3 - <<'PY'
import json
with open('build/simulators.json') as source:
    groups = json.load(source)['devices']
candidates = [d for runtime, devices in groups.items() if '.iOS-' in runtime
              for d in devices if d['isAvailable'] and d['name'].startswith('iPhone')]
if not candidates:
    raise SystemExit('No available iPhone simulator runtime; install one in Xcode')
print(candidates[0]['udid'])
PY
)
BLURCHECK_RESULT_PATH="build/Tests-$(date -u +%Y%m%dT%H%M%SZ)-$$.xcresult"
xcodebuild -project BlurCheck.xcodeproj -scheme BlurCheck \
  -destination "platform=iOS Simulator,id=$BLURCHECK_SIMULATOR_ID" \
  -parallel-testing-enabled NO -derivedDataPath build/TestDerivedData \
  CODE_SIGNING_ALLOWED=NO build-for-testing
xcodebuild -project BlurCheck.xcodeproj -scheme BlurCheck \
  -destination "platform=iOS Simulator,id=$BLURCHECK_SIMULATOR_ID" \
  -parallel-testing-enabled NO -derivedDataPath build/TestDerivedData \
  -resultBundlePath "$BLURCHECK_RESULT_PATH" CODE_SIGNING_ALLOWED=NO test-without-building
