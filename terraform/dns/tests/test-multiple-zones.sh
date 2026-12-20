#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
workdir="$(mktemp -d)"
trap 'rm -r -- "$workdir"' EXIT

mkdir "$workdir/zones"
cp "$root"/*.tf "$root/.terraform.lock.hcl" "$workdir/"
cp "$root"/tests/fixtures/*.yaml "$workdir/zones/"
cp "$root/tests/fixtures/multiple-zones.tftest.hcl" "$workdir/"

tofu -chdir="$workdir" init -backend=false -lockfile=readonly
tofu -chdir="$workdir" test
