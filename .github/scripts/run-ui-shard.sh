#!/bin/bash
set -eu

if [ -z "${SIM_UDID:-}" ]; then
  SIM_UDID=$(python3 - <<'PY'
import json, subprocess
runtimes = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "runtimes", "-j"]))
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
ios = [r for r in runtimes.get("runtimes", []) if r.get("isAvailable") and "iOS" in r.get("name", "")]
ios.sort(key=lambda r: [int(p) for p in r.get("version", "0").split(".") if p.isdigit()], reverse=True)
preferred = [r for r in ios if r.get("version", "").startswith("27")] or [r for r in ios if r.get("version", "").startswith("26")] or ios
runtime_id = preferred[0]["identifier"]
phones = [d for d in devices.get("devices", {}).get(runtime_id, []) if d.get("isAvailable") and d.get("name", "").startswith("iPhone")]
prefer = ["iPhone 17 Pro", "iPhone 16 Pro", "iPhone 17", "iPhone 16"]
phone = min(phones, key=lambda d: prefer.index(d["name"]) if d["name"] in prefer else 100)
print(phone["udid"])
PY
  )
fi

XCTESTRUN=$(find "$DERIVED_DATA/Build/Products" -name '*.xctestrun' -print -quit)
test -n "$XCTESTRUN"
RESULT="$RUNNER_TEMP/VECTOUITests.xcresult"
rm -rf "$RESULT"
set +e
xcodebuild test-without-building \
  -xctestrun "$XCTESTRUN" \
  -destination "platform=iOS Simulator,id=${SIM_UDID}" \
  -destination-timeout 180 \
  -only-testing:"$ONLY_TESTING" \
  -resultBundlePath "$RESULT"
status=$?
set -e

mkdir -p "$RUNNER_TEMP/uitest-artifacts/screenshots"
if [ -d "$RESULT" ]; then
  cp -R "$RESULT" "$RUNNER_TEMP/uitest-artifacts/"
fi
RESULT_BUNDLE="$RESULT" SCREENSHOT_DIR="$RUNNER_TEMP/uitest-artifacts/screenshots" python3 .github/scripts/export-screenshots.py
exit "$status"
