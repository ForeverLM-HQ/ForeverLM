#!/bin/bash
# A commit that changes what a learner sees says which DESIGN.md rules and which
# pages of Apple's Human Interface Guidelines (the apple-design skill) it was
# checked against, so both are read before the change lands, not after.
#   scripts/check-design-review.sh <commit message file>   (the commit-msg hook)
# Install in a clone, beside the open-tree check:
#   printf '#!/bin/bash\nroot="$(git rev-parse --show-toplevel)"\n"$root/scripts/check-open-tree.sh" --message "$1" || exit 1\n[ ! -x "$root/scripts/check-design-review.sh" ] || exec "$root/scripts/check-design-review.sh" "$1"\n' > .git/hooks/commit-msg
#   chmod +x .git/hooks/commit-msg
#
# The message needs a line such as
#   Design: DESIGN.md and HIG reviewed; app addresses render as titles; HIG buttons, color
# A change with nothing to see still says so: "Design: DESIGN.md and HIG reviewed; nothing visible".
# A merge, a revert or a fixup is exempt.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
msg_file="${1:?needs the commit message file}"
message=$(grep -v '^#' "$msg_file" || true)

# What a learner sees: the apps' Swift views and the web renderers they host
# (chat, Page editor, map, published page), not their tests.
ui_files=$(git diff --cached --name-only --diff-filter=ACMR | grep -E \
  '^ForeverLMApp/(App|iOS|iOSShare|iOSWidget|Watch|Shared/Views)/.*\.swift$|^ForeverLMApp/Web/.*\.(m?js|html|css)$' \
  | grep -vE '(Tests?|Mock|\.test|\.spec)[^/]*\.[a-z]+$' || true)
[ -z "$ui_files" ] && exit 0

first=$(printf '%s\n' "$message" | sed -n '1p')
case "$first" in Merge\ *|Revert\ *|fixup!*|squash!*) exit 0 ;; esac

design=$(printf '%s\n' "$message" | grep -E '^Design: ' || true)
if [[ "$design" == *DESIGN.md* && "$design" == *HIG* ]]; then
  exit 0
fi

{
  echo "refused: this commit changes what a learner sees:"
  printf '  %s\n' $ui_files
  echo "Read DESIGN.md, check the change against it (no foreverlm:// address shown as text,"
  echo "text wraps inside its container, ...) and against the apple-design skill (Apple's"
  echo "Human Interface Guidelines, https://github.com/dickwu/apple-design-skill), and add"
  echo "one line to the message:"
  echo "  Design: DESIGN.md and HIG reviewed; <the rules and HIG pages this change touches>"
} >&2
exit 1
