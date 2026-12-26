#!/bin/bash
# Xcode Cloud runs this after xcodebuild, also when the build failed.
set -euo pipefail
[ -n "${FOREVERLM_CI_KEYS:-}" ] || exit 0
cd "$CI_PRIMARY_REPOSITORY_PATH"
source ForeverLMApp/ci_scripts/private_half.sh
exec bash ForeverLMApp/scripts/xcode_cloud.sh finish
