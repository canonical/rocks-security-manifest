#!/usr/bin/env bats
# runs gen_manifest on made up part, stage and prime directories. needs dpkg, jq and zstd, but not rockcraft

wall=var/lib/chisel/manifest.wall
query=usr/share/rocks/dpkg.query

setup() {
    rock=$(mktemp -d)
    mkdir -p "$rock"/{stage/var/lib/dpkg/updates,prime}
}

teardown() {
    rm -rf "$rock"
}

add_wall() { # <part> <package>
    local dir="$rock/parts/$1/install/${wall%/*}"
    mkdir -p "$dir"
    {
        printf '{"jsonwall":"1.0","schema":"1.0","count":3}\n'
        printf '{"kind":"package","name":"%s","version":"1","sha256":"aa","arch":"amd64"}\n' "$2"
        printf '{"kind":"slice","name":"%s_bins"}\n' "$2"
    } | zstd -qf -o "$dir/manifest.wall"
}

stage_wall() { # <part>, hard-linked like craft-parts does
    mkdir -p "$rock/stage/${wall%/*}"
    ln "$rock/parts/$1/install/$wall" "$rock/stage/$wall"
}

control() { # <package> [extra line]...
    printf '%s\n' "Package: $1" "${@:2}" \
        'Version: 1' 'Architecture: all' 'Maintainer: test' 'Description: test'
}

add_deb() { # <part> <package>
    mkdir -p "$rock/deb/DEBIAN" "$rock/parts/$1/stage_packages"
    control "$2" > "$rock/deb/DEBIAN/control"
    dpkg-deb -b "$rock/deb" "$rock/parts/$1/stage_packages/$2.deb" > /dev/null
}

gen() {
    run env CRAFT_STAGE="$rock/stage" CRAFT_PRIME="$rock/prime" \
        CRAFT_PART_NAME="${part:-deb-security-manifest}" \
        CRAFT_PART_INSTALL="$rock/parts/${part:-deb-security-manifest}/install" \
        "$BATS_TEST_DIRNAME/../gen_manifest"
    printf '%s\n' "$output"
}

passes() {
    gen
    [ "$status" -eq 0 ]
}

fails_with() { # <message>
    gen
    [ "$status" -ne 0 ]
    grep -qF "$1" <<< "$output"
}

lists() { # <line>...
    local line
    grep -qxF '# dpkg-query' "$rock/prime/$query"
    sed '1,/^# dpkg-query$/d' "$rock/prime/$query" > "$rock/listed"
    for line in "$@"; do
        printf '%s\n' "$line"
    done > "$rock/expected"
    diff "$rock/listed" "$rock/expected"
}

wall_has() { # <stage|prime> <package>...
    zstd -dcq "$rock/$1/$wall" | jq -r 'select(.kind == "package") | .name' > "$rock/names"
    shift
    printf '%s\n' "$@" | diff "$rock/names" -
}

@test "no package sources gives a warning and an empty list" {
    passes
    lists
    grep '^warning: no packages found' <<< "$output"
    grep '^# os-release' "$rock/prime/$query"
}

@test "the same package from two sources is listed once" {
    add_deb app hello
    add_wall tools hello
    passes
    lists ii,hello,1,,
}

@test "parts with a slash in their name are found" {
    add_deb flask-framework/runtime-libs curl
    add_wall flask-framework/app hello
    add_wall tools jq
    part=security/manifest passes
    lists ii,curl,1,, ii,hello,1,, ii,jq,1,,
    wall_has prime hello jq
}

@test "a chisel manifest excluded from stage is written to prime" {
    add_wall app hello
    passes
    wall_has prime hello
    [ ! -e "$rock/stage/$wall" ]
}

@test "a chisel manifest only in stage is listed and written to prime" {
    add_wall app hello
    stage_wall app
    rm "$rock/parts/app/install/$wall"
    passes
    lists ii,hello,1,,
    wall_has prime hello
}

@test "several chisel manifests are merged in prime and stage, but not in the parts" {
    add_wall app hello
    add_wall tools jq
    stage_wall tools
    cp "$rock/parts/tools/install/$wall" "$rock/before"
    passes
    passes
    lists ii,hello,1,, ii,jq,1,,
    wall_has prime hello jq
    wall_has stage hello jq
    cmp "$rock/before" "$rock/parts/tools/install/$wall"
}

@test "the dpkg database, debs and chisel manifests are all listed" {
    control libssl3 'Status: install ok installed' 'Source: openssl (3.0)' \
        > "$rock/stage/var/lib/dpkg/status"
    add_deb app curl
    add_wall tools jq
    passes
    lists ii,curl,1,, ii,jq,1,, libssl3=1,openssl=3.0
    [ "$(grep -c '^warning' <<< "$output")" -eq 0 ]
}

@test "a broken dpkg database fails" {
    printf 'not a status file\n' > "$rock/stage/var/lib/dpkg/status"
    fails_with "parsing file"
}

@test "a broken deb fails" {
    add_deb app hello
    printf 'not a deb' > "$rock/parts/app/stage_packages/bad.deb"
    fails_with "bad.deb"
}

@test "a truncated chisel manifest fails" {
    add_wall app hello
    zstd -dcq "$rock/parts/app/install/$wall" | head -n 1 > "$rock/cut"
    zstd -qf "$rock/cut" -o "$rock/parts/app/install/$wall"
    fails_with "not a complete manifest"
}

@test "a dpkg.query from another part fails" {
    mkdir -p "$rock/stage/${query%/*}"
    printf '# os-release\n' > "$rock/stage/$query"
    fails_with "another part already has a $query"
    [ ! -e "$rock/prime/$query" ]
}

@test "tools which the rock stages are not used" {
    add_deb app hello
    mkdir -p "$rock/stage/usr/bin"
    printf '#!/bin/sh\nexit 1\n' > "$rock/stage/usr/bin/dpkg-deb"
    chmod +x "$rock/stage/usr/bin/dpkg-deb"
    PATH="$rock/stage/usr/bin:$PATH" passes
    lists ii,hello,1,,
}
