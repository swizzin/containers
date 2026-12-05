#!/usr/bin/env bash
# Print the CI matrix for the simple apps changed between two commits.
#
#   hack/app-matrix.sh <before> <after> [<app>...]
#
# With no app name the matrix covers every changed app; naming apps narrows it
# to those (which is how a workflow_dispatch builds one app without a diff).
# `--all` as <before> makes every app a candidate.
# One JSON object with two keys:
#
#   apps  [{app, version}, ...]                 one per changed app
#   legs  [{app, version, arch, platform, runs_on}, ...]
#                                               two per app, amd64 then arm64
#
# apps.yml's build job is the legs, its manifest job is the apps;
# apps-pull-request.yml uses only the legs. An empty change set prints empty
# arrays, which the workflows treat as "nothing to do" rather than as an error.

set -euo pipefail

usage() {
    printf 'usage: %s <before> <after>\n' "${0##*/}" >&2
    exit 2
}

[[ $# -ge 2 ]] || usage
before="${1}"
after="${2}"
shift 2

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

for app in $("${repo_root}/hack/changed-apps.sh" "${before}" "${after}"); do
    if [[ $# -gt 0 ]]; then
        wanted=0
        for name in "$@"; do
            [[ ${app} == "${name}" ]] && wanted=1
        done
        [[ ${wanted} -eq 1 ]] || continue
    fi
    printf '%s\t%s\n' "${app}" "$("${repo_root}/hack/app-version.sh" "${app}")"
done | jq -R -s -c '
    split("\n") | map(select(length > 0) | split("\t")) |
    {
        apps: map({app: .[0], version: .[1]}),
        legs: (map({app: .[0], version: .[1]}) | map(
            . + {arch: "amd64", platform: "linux/amd64", runs_on: ["ubuntu-24.04"]},
            . + {arch: "arm64", platform: "linux/arm64", runs_on: ["ubuntu-24.04-arm"]}
        ))
    }'
