#!/bin/sh
# Download the Trigeiro instances (751, and the six tr* of LOTSIZELIB, which are
# among them) and tr12-30 of MIPLIB 2017, check them, and convert them to JSON in
# instances/trigeiro and instances/miplib. They are not committed: neither
# source states a licence.
set -eu

cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fetch() { # URL FILE SHA256
    curl -fsSL -o "$tmp/$2" "$1"
    echo "$3  $tmp/$2" | sha256sum -c -
}

fetch https://suerie.de/testsets/clspl/data.tar.bz2 data.tar.bz2 \
    ea1d692c97065ff84dd54ba4769c83f058e4afc0bc2f9a92203da04fcf3d492b
fetch https://suerie.de/testsets/clspl/conv_ttm_new.txt conv_ttm_new.txt \
    9dbd6e35e125886067d59a986983450ade02f5c6aa0a925cc83ec94128d72f92
fetch https://miplib.zib.de/WebData/instances/tr12-30.mps.gz tr12-30.mps.gz \
    94f8cf2fd2fc920ed6ea2452b0755aeec110eb8404716554485c25e7a1e06a3d

mkdir -p "$tmp/suerie" instances/miplib
tar -xjf "$tmp/data.tar.bz2" -C "$tmp/suerie"
gunzip "$tmp/tr12-30.mps.gz"
julia --project=. tools/from_suerie.jl "$tmp/suerie" "$tmp/conv_ttm_new.txt" instances/trigeiro
julia --project=. tools/from_mps.jl "$tmp/tr12-30.mps" instances/miplib/tr12-30.json
