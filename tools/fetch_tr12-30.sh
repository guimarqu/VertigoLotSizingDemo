#!/bin/sh
# Download tr12-30 from MIPLIB 2017 and convert it to instances/tr12-30.json.
set -eu

cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/tr12-30.mps.gz" https://miplib.zib.de/WebData/instances/tr12-30.mps.gz
gunzip "$tmp/tr12-30.mps.gz"
julia --project=. tools/from_mps.jl "$tmp/tr12-30.mps" instances/tr12-30.json
