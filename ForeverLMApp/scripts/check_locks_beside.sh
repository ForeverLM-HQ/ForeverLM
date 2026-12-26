#!/bin/bash
# The two slowest build phases, check_lock_reentry.py and
# check_main_thread_blocking.py, side by side. A build phase holds the compile
# up until it ends, 40 seconds for these two on a cold machine. A build in the
# cloud sets FOREVERLM_LOCKS_CHECKED_BESIDE=1, which makes the phases pass, and
# runs this next to xcodebuild. It must also wait for this and fail with it.
cd "$(dirname "$0")/.." || exit 1
unset FOREVERLM_LOCKS_CHECKED_BESIDE
python3 scripts/check_lock_reentry.py &
first=$!
python3 scripts/check_main_thread_blocking.py
status=$?
wait "$first" || status=1
exit "$status"
