#! /bin/bash

# ensure the script runs from the directory where it is located
cd "$(dirname "$0")" || exit 1

# stop at the first check which fails, and say which one
trap 'printf "error on line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2; exit 1' ERR

printf '%s\n' "Pulling local repo tarball for testing"
repo_tar=./repo.tar
rm -f "$repo_tar"
repo_tmp_tar=$(mktemp)
tar -cf "$repo_tmp_tar" ../../
mv "$repo_tmp_tar" "$repo_tar"

# build and load the rock
rockcraft pack
rockcraft.skopeo --insecure-policy copy \
    oci-archive:manifest_latest_amd64.rock \
    docker-daemon:manifest:latest

# extract the manifest from the docker image
manifest=$(mktemp)
docker run --rm manifest:latest exec busybox cat "/usr/share/rocks/dpkg.query" > "$manifest"

printf '%s\n' "Testing manifest exists and is not empty."
test -s "$manifest"

printf '%s\n' "Ensure manifest contains expected headers"
grep -P "^# os-release" "$manifest" > /dev/null
grep -P "^# dpkg-query" "$manifest" > /dev/null

printf '%s\n' "Ensure manifest contains expected content"
grep -P "^ii,busybox," "$manifest" > /dev/null
grep -P "^ii,hello," "$manifest" > /dev/null
grep -P "^ii,openssl," "$manifest" > /dev/null

printf '%s\n' "Ensure the chisel manifest covers both parts"
packages=$(docker run --rm manifest:latest exec busybox cat "/var/lib/chisel/manifest.wall" \
    | zstd -dcq | jq -r 'select(.kind == "package") | .name')
grep -x "hello" <<< "$packages" > /dev/null
grep -x "openssl" <<< "$packages" > /dev/null
