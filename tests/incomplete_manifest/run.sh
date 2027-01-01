#! /bin/bash

# gen_manifest must fail when a package source is present but unreadable, and
# must accept a source that is absent. Runs on the host, without rockcraft.

# ensure the script runs from the directory where it is located
cd "$(dirname "$0")"

source ../common.sh

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

run_gen_manifest() {
    CRAFT_PRIME="$work_dir/$1/prime" CRAFT_STAGE="$work_dir/$1/stage" \
        bash ../../gen_manifest > "$work_dir/$1.log" 2>&1
}

log INFO "Ensure absent sources are accepted"
mkdir -p "$work_dir/absent/prime" "$work_dir/absent/stage"
run_gen_manifest absent
grep "^# dpkg-query" "$work_dir/absent/prime/usr/share/rocks/dpkg.query" > /dev/null

log INFO "Ensure an unreadable chisel manifest fails"
mkdir -p "$work_dir/chisel/prime" "$work_dir/chisel/stage/var/lib/chisel"
echo "not zstd" > "$work_dir/chisel/stage/var/lib/chisel/manifest.wall"
if run_gen_manifest chisel; then false; fi

log INFO "Ensure an unreadable dpkg database fails"
mkdir -p "$work_dir/dpkg/prime/var/lib/dpkg" "$work_dir/dpkg/stage"
echo "not a dpkg status file" > "$work_dir/dpkg/prime/var/lib/dpkg/status"
if run_gen_manifest dpkg; then false; fi
