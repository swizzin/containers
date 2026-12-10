#!/usr/bin/env bash
# Keep every `ADD --checksum=sha256:${NAME}` line true, for every variant.
#
#   hack/pins.sh [--check|--write] apps/<name>/Dockerfile...
#
# For each such line: expand the URL from the Dockerfile's own `ARG` defaults,
# fetch it, and compare its sha256 with the ARG the line names. ARGs follow
# Docker's scopes: a global ARG reaches every stage, a stage's own value wins
# inside it, and a stage that re-declares an ARG without a value inherits the
# global default -- which is the line --write rewrites.
#
# A variant overrides those defaults: metadata.yaml's `build_args` are the
# --build-arg values its image is built with, so every variant is checked again
# with its pairs overlaid on the Dockerfile, and a mismatched sha256 is written
# back where that variant's pair lives -- metadata.yaml's build_args when the
# variant names it, the Dockerfile's ARG when it does not. APP_VERSION is the
# one ARG no file defaults: the workflows take it from the app's metadata.yaml,
# so that version line is where a URL's version comes from.
#
# --check (the default) prints each mismatch and exits 1. --write replaces only
# the 64-hex value of the pair that is stale, and exits 0. A URL that cannot be
# fully expanded, or that does not download, is an error (exit 2), never a
# skip: a pin nobody checked is the build that fails later.

set -euo pipefail

usage() {
    printf 'usage: %s [--check|--write] apps/<name>/Dockerfile...\n' "${0##*/}" >&2
    exit 2
}

mode="check"
case "${1:-}" in
    --check) shift ;;
    --write) mode="write"; shift ;;
esac
[[ $# -gt 0 ]] || usage

for tool in awk curl mktemp sed sha256sum; do
    command -v "${tool}" >/dev/null 2>&1 || {
        printf 'pins: host tool not found: %s\n' "${tool}" >&2
        exit 2
    }
done

tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT

current_file=""
# ARGs resolved from the Dockerfile: gval holds the ones declared before the
# first FROM, sval the ones a stage declares with a value, both keyed by the
# stage a lookup happens in. ov is the variant's overlay, mdline the line in
# metadata.yaml its build_args are on.
declare -A gval=() gline=() sval=() sline=() ov=() mdline=() fetched=()
declare -a pin_name=() pin_url=() pin_line=() pin_stage=()
stage=0

# Value of an ARG as a pin sees it, or a failure -- never an empty success,
# which is how an unexpanded URL would end up silently empty.
resolve() { # <name> <stage>
    local name="${1}" key="${2}:${1}" meta version
    # A build_arg first: --build-arg overrides a default wherever it is
    # declared, a stage's own ARG included, so a variant's pair is the value
    # its image is built with.
    if [[ -n ${ov[${name}]+set} ]]; then
        printf '%s' "${ov[${name}]}"
        return 0
    fi
    if [[ -n ${sval[${key}]+set} ]]; then
        printf '%s' "${sval[${key}]}"
        return 0
    fi
    if [[ -n ${gval[${name}]+set} ]]; then
        printf '%s' "${gval[${name}]}"
        return 0
    fi
    if [[ ${name} == APP_VERSION ]]; then
        meta="$(dirname -- "${current_file}")/metadata.yaml"
        if [[ -f ${meta} ]]; then
            version=$(awk -F'"' '/^version:[[:space:]]*"/ { print $2; exit }' "${meta}")
            if [[ -n ${version} ]]; then
                printf '%s' "${version}"
                return 0
            fi
        fi
    fi
    return 1
}

# Where that value is written: the Dockerfile line that declares it, or the
# metadata.yaml line the variant's build_args are on.
resolve_where() { # <name> <stage>
    local name="${1}" key="${2}:${1}"
    if [[ -n ${ov[${name}]+set} ]]; then
        printf 'metadata.yaml:%s' "${mdline[${name}]}"
    elif [[ -n ${sval[${key}]+set} ]]; then
        printf 'Dockerfile:%s' "${sline[${key}]}"
    elif [[ -n ${gval[${name}]+set} ]]; then
        printf 'Dockerfile:%s' "${gline[${name}]}"
    else
        return 1
    fi
}

# One download per URL per run: the Dockerfile's defaults, a variant that
# restates them, and two variants that share a URL ask the same question.
fetch_sha() { # <url>
    local url="${1}" out sha
    if [[ -n ${fetched[${url}]+set} ]]; then
        printf '%s' "${fetched[${url}]}"
        return 0
    fi
    out=$(mktemp "${tmp}/pin.XXXXXX")
    if ! curl -fsSL --retry 3 --retry-delay 2 --retry-connrefused \
        -o "${out}" "${url}"; then
        printf 'pins: cannot download: %s\n' "${url}" >&2
        return 1
    fi
    sha=$(sha256sum "${out}" | awk '{ print $1 }')
    fetched[${url}]=${sha}
    printf '%s' "${sha}"
}

# The variants of the app beside this Dockerfile, as `<tag>|<line>|<args>` rows.
# A variant with no build_args overrides nothing and is not a row.
variants() { # <metadata>
    local meta="${1}"
    [[ -f ${meta} ]] || return 0
    awk '
        /^variants:/ { invar = 1; next }
        invar && /^[^[:space:]#]/ { invar = 0 }
        invar && /^[[:space:]]+- tag:/ {
            tag = $0
            sub(/^[[:space:]]+- tag:[[:space:]]*/, "", tag)
            next
        }
        invar && /^[[:space:]]+build_args:/ {
            args = $0
            sub(/^[[:space:]]+build_args:[[:space:]]*/, "", args)
            gsub(/^"|"$/, "", args)
            printf "%s|%d|%s\n", tag, NR, args
        }
    ' "${meta}"
}

checked=0
failed=0
written=0
status=0

# One pass over the pins with the ARGs as they resolve now: the Dockerfile's
# defaults when the overlay is empty, a variant's pairs when it is not.
check_pins() { # <Dockerfile> <label>
    local file="${1}" label="${2}" i name url expanded var value pinned actual
    local before after where kind where_line target line_text hits pass=0
    for ((i = 0; i < ${#pin_name[@]}; i++)); do
        name="${pin_name[i]}"
        expanded="${pin_url[i]}"
        for _ in 1 2 3 4; do
            if [[ ! ${expanded} =~ ^(.*)\$\{([A-Za-z_][A-Za-z0-9_]*)\}(.*)$ ]]; then
                break
            fi
            before="${BASH_REMATCH[1]}"
            var="${BASH_REMATCH[2]}"
            after="${BASH_REMATCH[3]}"
            if ! value=$(resolve "${var}" "${pin_stage[i]}"); then
                printf 'pins: %s:%s: %s names %s, which this file leaves to the build\n' \
                    "${file}" "${pin_line[i]}" "${name}" "${var}" >&2
                exit 2
            fi
            expanded="${before}${value}${after}"
        done
        if [[ ${expanded} == *'$'* ]]; then
            printf 'pins: %s:%s: unresolved URL: %s\n' \
                "${file}" "${pin_line[i]}" "${expanded}" >&2
            exit 2
        fi
        if ! pinned=$(resolve "${name}" "${pin_stage[i]}"); then
            printf 'pins: %s:%s: %s has no value in this stage\n' \
                "${file}" "${pin_line[i]}" "${name}" >&2
            exit 2
        fi
        actual=$(fetch_sha "${expanded}") || exit 2
        checked=$((checked + 1))
        pass=$((pass + 1))
        if [[ ${pinned} == "${actual}" ]]; then
            continue
        fi
        failed=$((failed + 1))
        printf '%s:%s: %s%s does not match %s (pinned %s, fetched %s)\n' \
            "${file}" "${pin_line[i]}" "${name}" "${label}" "${expanded}" "${pinned}" "${actual}"
        if [[ ${mode} == check ]]; then
            status=1
            continue
        fi
        if [[ ! ${pinned} =~ ^[0-9a-f]{64}$ ]]; then
            printf 'pins: %s:%s: %s is not a sha256: %s\n' \
                "${file}" "${pin_line[i]}" "${name}" "${pinned}" >&2
            exit 2
        fi
        if ! where=$(resolve_where "${name}" "${pin_stage[i]}"); then
            printf 'pins: %s:%s: %s is not declared with a value anywhere\n' \
                "${file}" "${pin_line[i]}" "${name}" >&2
            exit 2
        fi
        kind="${where%%:*}"
        where_line="${where#*:}"
        if [[ ${kind} == Dockerfile ]]; then
            target="${file}"
        else
            target="$(dirname -- "${file}")/metadata.yaml"
        fi
        # The rewrite is the pinned value alone: `NAME=` plus a hex string
        # appears once on the line that holds it, or this is not the pair the
        # ADD line reads and guessing at it would corrupt a pin.
        line_text=$(sed -n "${where_line}p" "${target}")
        hits=$(grep -oF "${name}=${pinned}" <<<"${line_text}" | wc -l || true)
        if [[ ${hits} -ne 1 ]]; then
            printf 'pins: %s:%s: line %s does not hold %s=%s\n' \
                "${file}" "${pin_line[i]}" "${where_line}" "${name}" "${pinned}" >&2
            exit 2
        fi
        sed -i "${where_line}s/${name}=${pinned}/${name}=${actual}/" "${target}"
        # Later passes in this run must see the value they would find on disk.
        if [[ ${kind} == Dockerfile ]]; then
            if [[ -n ${sval["${pin_stage[i]}:${name}"]+set} ]]; then
                sval["${pin_stage[i]}:${name}"]=${actual}
            else
                gval[${name}]=${actual}
            fi
        else
            ov[${name}]=${actual}
        fi
        written=$((written + 1))
        printf '%s:%s: %s rewritten (was %s)\n' \
            "${target}" "${where_line}" "${name}" "${pinned}"
    done
    printf 'ok   %s%s: %s pins\n' "${file}" "${label}" "${pass}"
}

for file in "$@"; do
    if [[ ! -f ${file} ]]; then
        printf 'pins: no such file: %s\n' "${file}" >&2
        exit 2
    fi
    current_file="${file}"
    gval=(); gline=(); sval=(); sline=()
    pin_name=(); pin_url=(); pin_line=(); pin_stage=()
    stage=0

    mapfile -t lines <"${file}"
    lineno=0
    logic=""
    logic_at=0

    for raw in "${lines[@]}"; do
        lineno=$((lineno + 1))
        [[ -n ${logic} ]] || logic_at=${lineno}
        if [[ ${raw: -1} == "\\" ]]; then
            logic+="${raw%\\}"
            continue
        fi
        logic+="${raw}"

        instr="${logic#"${logic%%[![:space:]]*}"}"
        word="${instr%%[[:space:]]*}"

        if [[ ${word} == FROM ]]; then
            stage=$((stage + 1))
        elif [[ ${word} == ARG ]]; then
            rest="${instr#"${word}"}"
            rest="${rest#"${rest%%[![:space:]]*}"}"
            if [[ ${rest} == *=* ]]; then
                name="${rest%%=*}"
                value="${rest#*=}"
                if ((stage)); then
                    sval["${stage}:${name}"]=${value}
                    sline["${stage}:${name}"]=${logic_at}
                else
                    gval[${name}]=${value}
                    gline[${name}]=${logic_at}
                fi
            fi
        elif [[ ${word} == ADD ]]; then
            read -ra tokens <<<"${instr#"${word}"}"
            if [[ ${tokens[0]:-} != --checksum=sha256:* ]]; then
                logic=""
                continue
            fi
            ref="${tokens[0]#--checksum=sha256:}"
            if [[ ! ${ref} =~ ^\$\{([A-Za-z_][A-Za-z0-9_]*)\}$ ]]; then
                printf 'pins: %s:%s: checksum is not one ARG reference: %s\n' \
                    "${file}" "${logic_at}" "${ref}" >&2
                exit 2
            fi
            if [[ ${#tokens[@]} -lt 2 ]]; then
                printf 'pins: %s:%s: no URL after the checksum\n' \
                    "${file}" "${logic_at}" >&2
                exit 2
            fi
            pin_name+=("${BASH_REMATCH[1]}")
            pin_url+=("${tokens[1]}")
            pin_line+=("${logic_at}")
            pin_stage+=("${stage}")
        fi
        logic=""
    done

    meta="$(dirname -- "${file}")/metadata.yaml"
    ov=(); mdline=()
    check_pins "${file}" ""
    while read -r row; do
        [[ -n ${row} ]] || continue
        variant="${row%%|*}"
        row="${row#*|}"
        where="${row%%|*}"
        args="${row#*|}"
        ov=(); mdline=()
        for pair in ${args}; do
            ov["${pair%%=*}"]="${pair#*=}"
            mdline["${pair%%=*}"]=${where}
        done
        check_pins "${file}" " (${variant})"
    done < <(variants "${meta}")
done

printf 'pins: %s checked, %s mismatched, %s rewritten\n' \
    "${checked}" "${failed}" "${written}"
exit "${status}"
