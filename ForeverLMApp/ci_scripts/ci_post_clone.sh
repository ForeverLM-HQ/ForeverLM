#!/bin/bash
# Xcode Cloud runs this after it clones the repository. A release needs the
# maintainers' private half; without their secret there is nothing to prepare.
set -euo pipefail
[ -n "${FOREVERLM_CI_KEYS:-}" ] || { echo "No release secret: nothing to prepare."; exit 0; }
cd "$CI_PRIMARY_REPOSITORY_PATH"
source ForeverLMApp/ci_scripts/private_half.sh
exec bash ForeverLMApp/scripts/xcode_cloud.sh prepare
