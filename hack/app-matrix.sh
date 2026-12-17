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
#   apps  [{app, version, description, licenses, variants}, ...]  one per changed app
#   legs  [{app, version, variant, build_args, arch, platform, runs_on}, ...]
#                                               two per app image
#
# An app with one image has `variants: []` and one leg per arch with an empty
# variant; an app with an image per variant (hack/app-variants.sh) has one entry
# in `variants` and one leg per variant per arch. apps.yml assembles the
# manifests from `apps` and its manifest job is the variants; its build job is
# the legs, and apps-pull-request.yml uses only the legs. An empty change set
# prints empty arrays, which the workflows treat as "nothing to do" rather than
# as an error.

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

legs=$(mktemp)
apps=$(mktemp)
trap 'rm -f "${legs}" "${apps}"' EXIT
: >"${legs}"
: >"${apps}"

for app in $("${repo_root}/hack/changed-apps.sh" "${before}" "${after}"); do
    if [[ $# -gt 0 ]]; then
        wanted=0
        for name in "$@"; do
            [[ ${app} == "${name}" ]] && wanted=1
        done
        [[ ${wanted} -eq 1 ]] || continue
    fi

    version=$("${repo_root}/hack/app-version.sh" "${app}")
    description=$("${repo_root}/hack/app-description.sh" "${app}")
    licenses=$("${repo_root}/hack/app-licenses.sh" "${app}")
    variants=$("${repo_root}/hack/app-variants.sh" "${app}")

    if [[ -z ${variants} ]]; then
        jq -cn --arg app "${app}" --arg version "${version}" \
            --arg description "${description}" --arg licenses "${licenses}" \
            '{app: $app, version: $version, description: $description,
              licenses: $licenses, variants: []}' >>"${apps}"
        for arch in amd64 arm64; do
            case "${arch}" in
                amd64) platform=linux/amd64; runs_on='["ubuntu-24.04"]' ;;
                arm64) platform=linux/arm64; runs_on='["ubuntu-24.04-arm"]' ;;
            esac
            jq -cn --arg app "${app}" --arg version "${version}" \
                --arg arch "${arch}" --arg platform "${platform}" \
                --argjson runs_on "${runs_on}" \
                '{app: $app, version: $version, variant: "", build_args: "",
                  arch: $arch, platform: $platform, runs_on: $runs_on}' >>"${legs}"
        done
        continue
    fi

    printf '%s\n' "${variants}" | jq -Rn -c \
        '[inputs | split("\t")
           | {variant: .[0], build_args: .[1], default: (.[2] == "1"),
              rolling: .[3]}]' \
        >"${apps}.variants"
    jq -cn --arg app "${app}" --arg version "${version}" \
        --arg description "${description}" --arg licenses "${licenses}" \
        --slurpfile variants "${apps}.variants" \
        '{app: $app, version: $version, description: $description,
          licenses: $licenses, variants: $variants[0]}' >>"${apps}"

    while IFS=$'\t' read -r variant build_args _; do
        for arch in amd64 arm64; do
            case "${arch}" in
                amd64) platform=linux/amd64; runs_on='["ubuntu-24.04"]' ;;
                arm64) platform=linux/arm64; runs_on='["ubuntu-24.04-arm"]' ;;
            esac
            jq -cn --arg app "${app}" --arg version "${version}" \
                --arg variant "${variant}" --arg build_args "${build_args}" \
                --arg arch "${arch}" --arg platform "${platform}" \
                --argjson runs_on "${runs_on}" \
                '{app: $app, version: $version, variant: $variant,
                  build_args: $build_args, arch: $arch, platform: $platform,
                  runs_on: $runs_on}' >>"${legs}"
        done
    done <<<"${variants}"
    rm -f "${apps}.variants"
done

jq -n -c --slurpfile apps "${apps}" --slurpfile legs "${legs}" \
    '{apps: $apps, legs: $legs}'
