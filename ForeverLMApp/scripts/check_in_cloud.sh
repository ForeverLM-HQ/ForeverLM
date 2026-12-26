#!/bin/bash
set -euo pipefail

# ─── Build and test this checkout on a Mac in the cloud ─────────────────────
# GitHub's Check workflow and Xcode Cloud both run this, so a change is checked
# the same way wherever a Mac is free. It signs nothing and publishes nothing.
#
#   check_in_cloud.sh <mac|iphone>
#
#   TESTS       Swift test types, separated by spaces; "all", or empty to build only
#   REPEAT      run each named test this many times
#   SCREENSHOT  launch arguments of the iPhone app, to photograph what it then
#               shows; several screens are separated by "|"
#   OUT         where the pictures go: OUT/drawn (by tests) and OUT/screens
#
# Lines that start with "::" are GitHub's annotations; elsewhere they are plain text.
# ─────────────────────────────────────────────────────────────────────────────

APP="${1:?mac or iphone}"
TESTS="${TESTS:-}" REPEAT="${REPEAT:-1}" SCREENSHOT="${SCREENSHOT:-}"
cd "$(dirname "$0")/.."
TREE="$(cd .. && pwd)"
OUT="${OUT:-$(mktemp -d)}"
WORK="$(mktemp -d)"
mkdir -p "$OUT/drawn" "$OUT/screens"

xcodebuild -version
if [ "$APP" = mac ]; then
  SCHEME="ForeverLM (macOS)" BUNDLE=ForeverLMMacUnitTests DESTINATION="platform=macOS,arch=arm64"
else
  DEVICE=$(xcrun simctl list devices available --json | python3 -c '
import json, re, sys
# A runtime can also be named for one model (".iOS-iPhone19..."); only plain versions count.
phones = {tuple(map(int, m[1].split("-"))): [d["udid"] for d in devices if "iPhone" in d["name"]]
          for runtime, devices in json.load(sys.stdin)["devices"].items()
          if (m := re.search(r"\.iOS-(\d+(?:-\d+)*)$", runtime))}
print(phones[max(v for v in phones if phones[v])][0])')
  SCHEME="ForeverLM (iOS)" BUNDLE=ForeverLMiOSUnitTests DESTINATION="platform=iOS Simulator,id=$DEVICE"
fi

# ─── The Xcode project, matched to project.yml ──────────────────────────────
command -v xcodegen >/dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install --quiet xcodegen
bash scripts/sync_project.sh
# A new file is in no target until the committed project names it. This run has
# it either way. Another XcodeGen version also reorders the project, so only the
# lines about files that came or went are printed.
python3 - <<'PY'
import re, subprocess
path = "ForeverLM.xcodeproj/project.pbxproj"
old = subprocess.run(["git", "show", f"HEAD:./{path}"], capture_output=True, text=True, check=True).stdout
new = open(path).read()
names = lambda text: set(re.findall(r"/\* (.+?) in (?:Sources|Resources) \*/", text))
moved = names(old) ^ names(new)
if moved:
    print(f"::warning::project.pbxproj is behind project.yml for {', '.join(sorted(moved))}; the lines to commit are in this step's log")
    for sign, text in (("-", old), ("+", new)):
        for number, line in enumerate(text.splitlines(), 1):
            if any(f"/* {name} " in line for name in moved):
                print(f"{sign}{number}:{line}")
PY

# ─── Build ──────────────────────────────────────────────────────────────────
# The app's own phase writes this file too, but it has to exist before.
bash scripts/generate_secrets.sh
project=(-project ForeverLM.xcodeproj -scheme "$SCHEME" -configuration Debug -destination "$DESTINATION" -derivedDataPath "$WORK/dd")
echo "Building $SCHEME, $(date -u +%T)"
# A cloud may end a build that prints nothing for long.
while sleep 60; do echo "  $(date -u +%T)"; done &
beat=$!
trap 'kill "$beat" 2>/dev/null || true' EXIT
xcodebuild build-for-testing "${project[@]}" -only-testing:"$BUNDLE" CODE_SIGNING_ALLOWED=NO > "$WORK/build.log" 2>&1 || {
  grep -E '(error|fatal error):' "$WORK/build.log" | sort -u | head -40 | sed "s|$TREE/||; s/^/::error::/"
  tail -20 "$WORK/build.log"
  exit 1
}
echo "Built, $(date -u +%T), $(grep -cE 'warning:' "$WORK/build.log" || true) warnings"

# ─── Test ───────────────────────────────────────────────────────────────────
result=0
if [ -n "$TESTS" ]; then
  only=()
  if [ "$TESTS" = all ]; then only=(-only-testing:"$BUNDLE")
  else for name in $TESTS; do only+=(-only-testing:"$BUNDLE/$name"); done; fi
  if [ "$REPEAT" -gt 1 ]; then only+=(-test-iterations "$REPEAT"); fi
  status=0
  # A test that draws what it lays out puts its pictures here.
  TEST_RUNNER_FOREVERLM_PICTURES="$OUT/drawn" xcodebuild test-without-building "${project[@]}" \
    -resultBundlePath "$WORK/tests.xcresult" "${only[@]}" CODE_SIGNING_ALLOWED=NO > "$WORK/test.log" 2>&1 || status=$?
  xcrun xcresulttool get test-results summary --path "$WORK/tests.xcresult" > "$WORK/summary.json" \
    || { tail -40 "$WORK/test.log"; exit 1; }
  if [ "$REPEAT" -gt 1 ]; then
    grep -E "^Test [Cc]ase .*(passed|failed)" "$WORK/test.log" | sed -E 's/ (on|\().*//' | sort | uniq -c || true
  fi
  # What the app itself noted, which says more than the failed check.
  if [ "$status" -ne 0 ] && [ "$APP" = iphone ]; then
    xcrun simctl boot "$DEVICE" 2>/dev/null || true
    xcrun simctl spawn "$DEVICE" log show --last 20m --style compact \
      --predicate 'subsystem BEGINSWITH "com.foreverlm"' 2>/dev/null | tail -150 || true
  fi
  STATUS=$status python3 - "$WORK/summary.json" <<'PY' || result=$?
import json, os, sys
d = json.load(open(sys.argv[1]))
for f in d.get("testFailures", []):
    text = " ".join(f.get("failureText", "").split())[:300]
    print(f"::error title={f.get('testIdentifierString', f.get('testName'))}::{text}")
ran = d.get("passedTests", 0) + d.get("failedTests", 0)
print(f"::notice title=Tests::{ran} ran, {d.get('failedTests', 0)} failed, {d.get('skippedTests', 0)} skipped")
# xcodebuild calls a filter that matches nothing a success.
sys.exit("no test ran: name the Swift types, not the suites' titles" if ran == 0 else int(os.environ["STATUS"]))
PY
fi

# ─── Photograph the iPhone app ──────────────────────────────────────────────
if [ -n "$SCREENSHOT" ] && [ "$APP" = iphone ]; then
  xcrun simctl boot "$DEVICE" 2>/dev/null || true
  xcrun simctl bootstatus "$DEVICE"
  xcrun simctl install "$DEVICE" "$WORK/dd/Build/Products/Debug-iphonesimulator/ForeverLM.app"
  IFS='|' read -ra screens <<< "$SCREENSHOT"
  for appearance in light dark; do
    xcrun simctl ui "$DEVICE" appearance "$appearance"
    for number in "${!screens[@]}"; do
      # The arguments are several words on purpose.
      # shellcheck disable=SC2086
      xcrun simctl launch --terminate-running-process "$DEVICE" com.foreverlm ${screens[$number]}
      sleep 12
      xcrun simctl io "$DEVICE" screenshot "$OUT/screens/$((number + 1))-$appearance.png"
    done
  done
fi

# Small copies, for a session that reads them over an API.
shopt -s nullglob
for file in "$OUT"/drawn/*.png "$OUT"/screens/*.png; do
  sips -Z 1100 -s format jpeg -s formatOptions 60 "$file" --out "${file%.png}.jpg" >/dev/null
done
exit "$result"
