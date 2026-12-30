#!/bin/bash
set -euo pipefail

# Builds the Mac or the iPhone app and runs its unit tests on a machine in the
# cloud. It signs nothing, needs no secret and publishes nothing. Two places run
# it: Xcode Cloud, for the maintainers, and .github/workflows/check.yml.
#
#   APP         mac or iphone
#   TESTS       test types to run, separated by spaces; "all", or empty to build only
#   REPEAT      run each named test this many times, to tell one that always fails
#               from one that sometimes does
#   SCREENSHOT  launch arguments for the iPhone app, to photograph what it then
#               shows (such as -foreverlm-uitest-app); several screens are
#               separated by "|"
#   WORK        a folder for what it makes; the pictures are left in $WORK/screens,
#               and small ones in $WORK/pictures
#
# The ::error:: lines are GitHub's annotations, and read well enough in a log. On
# GitHub a picture is also printed, as JPEG lines between ::group:: marks, for a
# session that can only read the log: cut the first five characters off and
# base64 -d them.

if [ "${GITHUB_ACTIONS:-}" != true ] && [ "${CI_XCODE_CLOUD:-}" != TRUE ]; then
    echo "✗ for a cloud machine only" >&2
    exit 1
fi
APP="${APP:?mac or iphone}"
TESTS="${TESTS:-}"
REPEAT="${REPEAT:-1}"
SCREENSHOT="${SCREENSHOT:-}"
WORK="${WORK:?a folder to work in}"
mkdir -p "$WORK"
cd "$(dirname "$0")/.."
ROOT="$(cd .. && pwd)"

# ─── The scheme and the device ──────────────────────────────────────────────
xcodebuild -version
echo "$(sysctl -n hw.ncpu) cores, $(($(sysctl -n hw.memsize) / 1073741824)) GB"
newest_iphone() {
    xcrun simctl list devices available --json | python3 -c '
import json, re, sys
# A runtime can also be named for one model (".iOS-iPhone19..."); only plain versions count.
phones = {tuple(map(int, m[1].split("-"))): [d["udid"] for d in devices if "iPhone" in d["name"]]
          for runtime, devices in json.load(sys.stdin)["devices"].items()
          if (m := re.search(r"\.iOS-(\d+(?:-\d+)*)$", runtime))}
print(phones[max(v for v in phones if phones[v])][0] if any(phones.values()) else "")'
}
case "$APP" in
    mac)
        SCHEME="ForeverLM (macOS)" BUNDLE=ForeverLMMacUnitTests
        DESTINATION="platform=macOS,arch=arm64" ;;
    iphone)
        SCHEME="ForeverLM (iOS)" BUNDLE=ForeverLMiOSUnitTests
        DEVICE=$(newest_iphone)
        if [ -z "$DEVICE" ]; then
            echo "No iPhone simulator here; downloading one"
            xcodebuild -downloadPlatform iOS > "$WORK/platform.log" 2>&1 || { tail -5 "$WORK/platform.log"; exit 1; }
            DEVICE=$(newest_iphone)
        fi
        [ -n "$DEVICE" ] || { echo "::error::this machine has no iPhone simulator"; exit 1; }
        DESTINATION="platform=iOS Simulator,id=$DEVICE" ;;
    *) echo "::error::APP is mac or iphone, not $APP"; exit 1 ;;
esac

# ─── The project ────────────────────────────────────────────────────────────
command -v xcodegen >/dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install --quiet xcodegen
bash scripts/sync_project.sh
# A new file is in no target until the committed project names it. This run
# has it either way. Another XcodeGen version also reorders the project, so
# only the lines about files that came or went are printed.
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
# A build that prints nothing for long can be taken for a hung one.
while sleep 120; do echo "  $(date -u +%T) still running"; done &
BEAT=$!
trap 'kill "$BEAT" 2>/dev/null || true' EXIT

echo "$(date -u +%T) Building"
# The app's own phase writes this file too, but it has to exist before.
bash scripts/generate_secrets.sh
bash scripts/check_locks_beside.sh > "$WORK/locks.log" 2>&1 &
LOCKS=$!
FOREVERLM_LOCKS_CHECKED_BESIDE=1 xcodebuild build-for-testing -project ForeverLM.xcodeproj -scheme "$SCHEME" \
    -configuration Debug -destination "$DESTINATION" -derivedDataPath "$WORK/dd" \
    -only-testing:"$BUNDLE" CODE_SIGNING_ALLOWED=NO > "$WORK/build.log" 2>&1 || {
        grep -E '(error|fatal error):' "$WORK/build.log" | grep -v '`- error:' | sort -u | head -40 | sed "s|$ROOT/||; s/^/::error::/"
        tail -20 "$WORK/build.log"
        exit 1
    }
wait "$LOCKS" || { sed 's/^/::error::/' "$WORK/locks.log"; exit 1; }
echo "$(date -u +%T) Built, $(grep -cE 'warning:' "$WORK/build.log" || true) warnings"

picture() {
    local name small
    name=$(basename "$1" .png)
    small="$WORK/pictures/$name.jpg"
    mkdir -p "$WORK/pictures"
    sips -Z 1100 -s format jpeg -s formatOptions 60 "$1" --out "$small" >/dev/null
    [ "${GITHUB_ACTIONS:-}" = true ] || { echo "Picture: $name.jpg"; return 0; }
    echo "::group::screenshot $name"
    base64 -i "$small" | fold -w 200 | sed 's/^/JPEG /'
    echo "::endgroup::"
}

# ─── Test ───────────────────────────────────────────────────────────────────
# A test that waits for something that never comes would hold the machine for
# hours. After five silent minutes this says where the app stands and ends it;
# xcodebuild counts that test as failed and goes on with the rest.
end_a_stuck_test() {
    local run="$1" host
    while kill -0 "$run" 2>/dev/null; do
        sleep 10
        [ $(($(date +%s) - $(stat -f %m "$WORK/test.log"))) -gt 300 ] || continue
        host=$(pgrep -f 'ForeverLM\.app/(Contents/MacOS/)?ForeverLM' | head -1) || true
        [ -n "$host" ] || continue
        echo "::error title=A test is stuck::nothing happened for five minutes; the last lines and the main thread follow"
        grep -E '^(.. )?Test ' "$WORK/test.log" | tail -5 || true
        sample "$host" 1 -mayDie -file "$WORK/stuck.txt" >/dev/null 2>&1 || true
        sed -n '/^Call graph/,$p' "$WORK/stuck.txt" 2>/dev/null | cut -c1-200 | head -70 || true
        kill -9 "$host" || true
        touch "$WORK/test.log"
    done
}

run_tests() {
    local only=() name status=0 run
    if [ "$TESTS" = all ]; then only=(-only-testing:"$BUNDLE")
    else for name in $TESTS; do only+=(-only-testing:"$BUNDLE/$name"); done; fi
    if [ "$REPEAT" -gt 1 ]; then only+=(-test-iterations "$REPEAT"); fi
    # A test that draws what it lays out puts its pictures here.
    mkdir -p "$WORK/drawn"
    export TEST_RUNNER_FOREVERLM_PICTURES="$WORK/drawn"
    xcodebuild test-without-building -project ForeverLM.xcodeproj -scheme "$SCHEME" \
        -configuration Debug -destination "$DESTINATION" -derivedDataPath "$WORK/dd" \
        -resultBundlePath "$WORK/tests.xcresult" "${only[@]}" CODE_SIGNING_ALLOWED=NO \
        > "$WORK/test.log" 2>&1 &
    run=$!
    end_a_stuck_test "$run"
    wait "$run" || status=$?
    xcrun xcresulttool get test-results summary --path "$WORK/tests.xcresult" > "$WORK/summary.json" \
        || { tail -40 "$WORK/test.log"; return 1; }
    # What a test measured (`MainThreadFreezeTests`, `vectorIndexHalfPrecisionKeepsScores`,
    # `textOfAnEditIsTheWholeText`), also when it passed.
    grep -oE '(MAIN_THREAD_(HELD|STACK)|VECTOR_SEARCH|LAYOUT_TEXT) .*' "$WORK/test.log" || true
    if [ "$REPEAT" -gt 1 ]; then
        grep -E "^Test [Cc]ase .*(passed|failed)" "$WORK/test.log" | sed -E 's/ (on|\().*//' | sort | uniq -c || true
    fi
    # What the app itself noted, which says more than the failed check.
    if [ "$status" -ne 0 ] && [ "$APP" = iphone ]; then
        xcrun simctl boot "$DEVICE" 2>/dev/null || true
        xcrun simctl spawn "$DEVICE" log show --last 20m --style compact \
            --predicate 'subsystem BEGINSWITH "com.foreverlm"' 2>/dev/null | tail -150 || true
    fi
    STATUS=$status python3 - "$WORK/summary.json" <<'PY'
import json, os, sys
d = json.load(open(sys.argv[1]))
for f in d.get("testFailures", []):
    text = " ".join(f.get("failureText", "").split())[:4000]
    print(f"::error title={f.get('testIdentifierString', f.get('testName'))}::{text}")
ran = d.get("passedTests", 0) + d.get("failedTests", 0)
print(f"::notice title=Tests::{ran} ran, {d.get('failedTests', 0)} failed, {d.get('skippedTests', 0)} skipped")
# xcodebuild calls a filter that matches nothing a success.
sys.exit("no test ran: name the Swift types, not the suites' titles" if ran == 0 else int(os.environ["STATUS"]))
PY
}

RESULT=0
if [ -n "$TESTS" ]; then
    echo "$(date -u +%T) Testing: $TESTS"
    run_tests || RESULT=$?
    echo "$(date -u +%T) Tested"
    for file in "$WORK"/drawn/*.png; do
        [ ! -e "$file" ] || picture "$file"
    done
fi

# ─── Photograph the iPhone app ──────────────────────────────────────────────
if [ -n "$SCREENSHOT" ] && [ "$APP" = iphone ]; then
    xcrun simctl boot "$DEVICE" 2>/dev/null || true
    xcrun simctl bootstatus "$DEVICE"
    xcrun simctl install "$DEVICE" "$WORK/dd/Build/Products/Debug-iphonesimulator/ForeverLM.app"
    mkdir -p "$WORK/screens"
    IFS='|' read -ra screens <<< "$SCREENSHOT"
    for appearance in light dark; do
        xcrun simctl ui "$DEVICE" appearance "$appearance"
        for number in "${!screens[@]}"; do
            # The arguments are several words on purpose.
            # shellcheck disable=SC2086
            xcrun simctl launch --terminate-running-process "$DEVICE" com.foreverlm ${screens[$number]}
            sleep 12
            shot="$WORK/screens/$((number + 1))-$appearance.png"
            xcrun simctl io "$DEVICE" screenshot "$shot"
            picture "$shot"
        done
    done
fi
exit "$RESULT"
