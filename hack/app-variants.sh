#!/usr/bin/env bash
# Print an app's image variants, one per line, tab-separated:
#
#   <tag suffix>	<docker build args>	<1 if the default variant>	<rolling tag>
#
#   hack/app-variants.sh <app>
#
# An app with one image has no `variants:` block and prints nothing. A variant
# block in apps/<app>/metadata.yaml is the only shape read here:
#
#   variants:
#     - tag: lt2.1.3
#       default: true
#       build_args: "LIBTORRENT_VERSION=2.1.3 LIBTORRENT_SHA256=..."
#       rolling: lt2.1
#
# The tag suffix names the image tags. The rolling tag follows the variant's
# newest build across releases; it is the tag suffix unless `rolling:` names
# one, which an app sets when its suffix carries a version that moves. the build args are handed to docker build
# as --build-arg, one per whitespace-separated word, so an app can vary any pin
# it builds from. hack/app-matrix.sh turns this into the CI matrix.

set -euo pipefail

if [[ $# -ne 1 ]]; then
    printf 'usage: %s <app>\n' "${0##*/}" >&2
    exit 2
fi

file="apps/${1}/metadata.yaml"
if [[ ! -f ${file} ]]; then
    printf 'app-variants: no such file: %s\n' "${file}" >&2
    exit 2
fi

python3 - "${file}" <<'PY'
import re
import sys

inside = False
item = None


def emit(entry):
    if not entry:
        return
    tag = entry.get('tag', '')
    if not tag:
        sys.exit(f'app-variants: a variant in {sys.argv[1]} has no tag')
    args = entry.get('build_args', '')
    default = '1' if entry.get('default', '').lower() == 'true' else '0'
    rolling = entry.get('rolling', '') or tag
    print(f'{tag}\t{args}\t{default}\t{rolling}')


for line in open(sys.argv[1], encoding='utf8'):
    line = line.rstrip('\n')
    stripped = line.strip()
    if not inside:
        if stripped == 'variants:':
            inside = True
        continue
    if line and not line[0].isspace():
        break
    if stripped.startswith('- '):
        emit(item)
        item = {}
        stripped = stripped[2:]
    if item is None or ':' not in stripped:
        continue
    key, value = stripped.split(':', 1)
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] == '"':
        value = value[1:-1]
    item[key.strip()] = value

emit(item)
PY
