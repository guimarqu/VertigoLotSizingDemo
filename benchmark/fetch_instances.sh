#!/usr/bin/env bash
# Fill benchmark/instances/. The sources state no licence, so the instances are
# downloaded (sha256 checked) and converted to JSON, never committed.
#
# usage: benchmark/fetch_instances.sh [PATTERN...]     e.g. 'F*' 'G6?'
#
# Default: the six tr* of LOTSIZELIB, G30, and ten instances of the set F.
set -euo pipefail
cd "$(dirname "$0")"

if [ $# -eq 0 ]; then
    set -- 'tr*' G30 F1 F3 F10 F20 F30 F41 F50 F55 F61 F70
fi
if [ ! -d ../instances/trigeiro ]; then
    ../tools/fetch_instances.sh
fi
mkdir -p instances
for pattern in "$@"; do
    for path in ../instances/trigeiro/$pattern.json; do
        if [ ! -e "$path" ]; then
            echo "no instance matches $pattern" >&2
            exit 1
        fi
        ln -sf "../../instances/trigeiro/$(basename "$path")" instances/
    done
done
echo "$(ls instances | wc -l) instances in benchmark/instances"
