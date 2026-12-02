#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "${1:?pass completed NNUE scratch root}" && pwd)
routes="$here/../atlas/horizon/kings/routes"
export PYTHONPATH="$here:$routes:$routes/..:$routes/../..:$routes/../../..:$here/../circuits:$here/..:$root/pychess${PYTHONPATH:+:$PYTHONPATH}"
export OPENBLAS_NUM_THREADS=1

tables="$root/manuscript/expansion/tables"
mkdir -p "$tables"

fetch() {
  local url=$1 output=$2
  if [[ ! -s "$output" ]]; then
    curl -fLsS --retry 3 --retry-delay 10 "$url" -o "$output.part"
    mv "$output.part" "$output"
  fi
}

inputs() {
  local base="https://tablebase.lichess.ovh/tables/standard/3-4-5-wdl"
  for material in KRPvKN KBPvKN KNPvKN KQPvKN KBPvKR KNPvKR KQPvKR; do
    fetch "$base/$material.rtbw" "$tables/$material.rtbw"
  done
}

build_audit() {
  local release=$1 commit=$2 patch=$3
  shift 3
  local native="$root/clean-$release" audit="$root/node-search/$release"
  mkdir -p "$(dirname "$audit")"
  if [[ ! -d "$audit/.git" ]]; then
    git -c advice.detachedHead=false clone --quiet --shared "$native" "$audit"
  fi
  test "$(git -C "$audit" rev-parse HEAD)" = "$commit"
  if ! git -C "$audit" apply --reverse --check "$here/$patch" 2>/dev/null; then
    git -C "$audit" apply "$here/$patch"
  fi
  for network in "$@"; do
    if [[ ! -s "$audit/src/$network" ]]; then
      cp "$native/src/$network" "$audit/src/"
    fi
  done
  make -C "$audit/src" -j "${NODE_SEARCH_JOBS:-8}" ARCH="${NODE_SEARCH_ARCH:-x86-64-avx2}" build
}

audit_141() {
  build_audit sf141 7262fd5d14810b7b495b5038e348a448fda1bcc3 search_audit.patch nn-13406b1dcbe0.nnue
}

audit_18() {
  build_audit sf18 cb3d4ee9b47d0c5aae855b12379378ea1439675c search_audit_sf18.patch \
    nn-c288c895ea92.nnue nn-37f18f62d772.nnue
}

step=${2:-all}
case "$step" in
  inputs)
    inputs
    ;;
  circuits|releases|search)
    inputs
    python3 "$here/unified_tactics.py" "$root" "$here/results" "$step"
    ;;
  nodes)
    audit_141
    python3 "$here/node_search.py" "$root" "$here/results" "${@:3}"
    ;;
  pathways)
    audit_141
    python3 "$here/path_search.py" "$root" "$here/results" "${@:3}"
    ;;
  replication)
    audit_141
    audit_18
    python3 "$here/search_replication.py" "$root" "$here/results" "${@:3}"
    ;;
  all)
    inputs
    python3 "$here/unified_tactics.py" "$root" "$here/results" circuits
    python3 "$here/unified_tactics.py" "$root" "$here/results" releases
    python3 "$here/unified_tactics.py" "$root" "$here/results" search
    ;;
  *)
    echo "Expected inputs, circuits, releases, search, nodes, pathways, replication, or all." >&2
    exit 2
    ;;
esac
