#!/usr/bin/env bash
# Print the simple apps changed between two commits.
#
#   hack/changed-apps.sh <before> <after>
#
# One name per line, sorted, for every apps/<name>/ (except qbittorrent, which
# has its own workflow) that exists at <after> and whose files differ between
# the two commits. A markdown-only change is not a reason to rebuild and
# republish the image, so .md files are left out of the comparison. <before> may be `--all`, and an unknown <before> means the
# same thing — every app is a candidate rather than none: a build skipped
# because the comparison failed is a publish that silently did not happen.

set -euo pipefail

usage() {
    printf 'usage: %s <before> <after>\n' "${0##*/}" >&2
    exit 2
}

[[ $# -eq 2 ]] || usage
before="${1}"
after="${2}"

if ! git rev-parse --verify --quiet "${after}^{commit}" >/dev/null; then
    printf 'changed-apps: no such commit: %s\n' "${after}" >&2
    exit 2
fi

if [[ ${before} != "--all" ]] && git rev-parse --verify --quiet "${before}^{commit}" >/dev/null; then
    changed=$(git diff --name-only "${before}" "${after}" -- apps)
else
    changed=$(git ls-tree -r --name-only "${after}" -- apps)
fi

while read -r app; do
    if [[ -f "apps/${app}/Dockerfile" ]]; then
        printf '%s\n' "${app}"
    fi
done < <(awk -F/ '$1 == "apps" && NF > 2 && $2 != "qbittorrent" && $0 !~ /\.md$/ { print $2 }' <<<"${changed}" | sort -u)
