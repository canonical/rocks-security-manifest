#!/usr/bin/env bats
# merges made up chisel manifests with _merge_walls from gen_manifest. needs jq and zstd

setup() {
    source "$BATS_TEST_DIRNAME/../gen_manifest"
    tmp=$(mktemp -d)
}

teardown() {
    rm -rf "$tmp"
}

make_a_and_b() { # makes the chisel manifests of two cuts, a.wall and b.wall
    input a <<'EOF'
{"kind":"content","slice":"a_bins","path":"/a1"}
{"kind":"content","slice":"a_bins","path":"/a2"}
{"kind":"content","slice":"a_bins","path":"/shared/"}
{"kind":"package","name":"a","version":"1","sha256":"aa","arch":"amd64"}
{"kind":"path","path":"/a1","mode":"0755","slices":["a_bins"],"sha256":"11","size":1,"inode":1}
{"kind":"path","path":"/a2","mode":"0755","slices":["a_bins"],"sha256":"11","size":1,"inode":1}
{"kind":"path","path":"/shared/","mode":"0755","slices":["a_bins"]}
{"kind":"slice","name":"a_bins"}
EOF
    input b <<'EOF'
{"kind":"content","slice":"b_bins","path":"/b&1"}
{"kind":"content","slice":"b_bins","path":"/b2"}
{"kind":"content","slice":"b_bins","path":"/shared/"}
{"kind":"package","name":"b","version":"2","sha256":"bb","arch":"amd64"}
{"kind":"path","path":"/b\u00261","mode":"0644","slices":["b_bins"],"sha256":"22","size":2,"inode":1}
{"kind":"path","path":"/b2","mode":"0644","slices":["b_bins"],"sha256":"22","size":2,"inode":1}
{"kind":"path","path":"/shared/","mode":"0755","slices":["b_bins"]}
{"kind":"slice","name":"b_bins"}
EOF
}

input() { # <name>, entries on stdin
    local lines
    cat > "$tmp/entries"
    lines=$(wc -l < "$tmp/entries")
    {
        # the count includes the first line itself
        printf '{"jsonwall":"1.0","schema":"%s","count":%s}\n' "${SCHEMA:-1.0}" "$((lines + 1))"
        cat "$tmp/entries"
    } | zstd -qf -o "$tmp/$1.wall"
}

merge() { # <input>...
    run _merge_walls "$tmp/out.wall" "${@/#/$tmp/}"
    printf '%s\n' "$output"
}

merges() { # <input>...
    merge "$@"
    [ "$status" -eq 0 ]
    zstd -dcq "$tmp/out.wall" > "$tmp/out"
}

merge_fails_with() { # <message> <input>...
    local message=$1
    shift
    merge "$@"
    [ "$status" -ne 0 ]
    grep -qF "$message" <<< "$output"
    [ ! -e "$tmp/out.wall" ]
}

disagrees_on() { # <what> <entry which conflicts with a.wall>
    input other <<< "$2"
    merge_fails_with "$1 differs between the cuts" a.wall other.wall
}

@test "slices are joined and hard links renumbered" {
    make_a_and_b
    merges a.wall b.wall
    diff "$tmp/out" - <<'EOF'
{"jsonwall":"1.0","schema":"1.0","count":16}
{"kind":"content","slice":"a_bins","path":"/a1"}
{"kind":"content","slice":"a_bins","path":"/a2"}
{"kind":"content","slice":"a_bins","path":"/shared/"}
{"kind":"content","slice":"b_bins","path":"/b2"}
{"kind":"content","slice":"b_bins","path":"/b\u00261"}
{"kind":"content","slice":"b_bins","path":"/shared/"}
{"kind":"package","name":"a","version":"1","sha256":"aa","arch":"amd64"}
{"kind":"package","name":"b","version":"2","sha256":"bb","arch":"amd64"}
{"kind":"path","path":"/a1","mode":"0755","slices":["a_bins"],"sha256":"11","size":1,"inode":1}
{"kind":"path","path":"/a2","mode":"0755","slices":["a_bins"],"sha256":"11","size":1,"inode":1}
{"kind":"path","path":"/b2","mode":"0644","slices":["b_bins"],"sha256":"22","size":2,"inode":2}
{"kind":"path","path":"/b\u00261","mode":"0644","slices":["b_bins"],"sha256":"22","size":2,"inode":2}
{"kind":"path","path":"/shared/","mode":"0755","slices":["a_bins","b_bins"]}
{"kind":"slice","name":"a_bins"}
{"kind":"slice","name":"b_bins"}
EOF
}

@test "cut order and duplicate cuts do not change the output" {
    make_a_and_b
    merges a.wall b.wall
    mv "$tmp/out" "$tmp/first"
    merges b.wall a.wall b.wall
    cmp "$tmp/first" "$tmp/out"
}

@test "hard link groups which share a path become one" {
    make_a_and_b
    input c <<'EOF'
{"kind":"path","path":"/a2","mode":"0755","slices":["c_bins"],"sha256":"11","size":1,"inode":1}
{"kind":"path","path":"/a3","mode":"0755","slices":["c_bins"],"sha256":"11","size":1,"inode":1}
EOF
    merges a.wall c.wall
    jq -r 'select(.inode) | "\(.path) \(.inode)"' "$tmp/out" > "$tmp/links"
    printf '%s\n' '/a1 1' '/a2 1' '/a3 1' | diff "$tmp/links" -
}

@test "conflicting cuts fail" {
    make_a_and_b
    disagrees_on "package a" '{"kind":"package","name":"a","version":"1.1","sha256":"ab","arch":"amd64"}'
    disagrees_on "path /a1" '{"kind":"path","path":"/a1","mode":"0700","slices":["c_bins"],"sha256":"11","size":1}'
    disagrees_on "path /a1" '{"kind":"path","path":"/a1","mode":"0755","slices":["c_bins"],"sha256":"33","size":1}'
    SCHEMA=2.0 disagrees_on "the manifest format" '{"kind":"slice","name":"c_bins"}'
}

@test "a directory with two modes gets the last one" {
    make_a_and_b
    input mode <<'EOF'
{"kind":"path","path":"/shared/","mode":"0775","slices":["c_bins"]}
EOF
    merges a.wall mode.wall
    grep -xF '{"kind":"path","path":"/shared/","mode":"0775","slices":["a_bins","c_bins"]}' "$tmp/out"
    merges mode.wall a.wall
    grep -xF '{"kind":"path","path":"/shared/","mode":"0755","slices":["a_bins","c_bins"]}' "$tmp/out"
}

@test "broken manifests fail" {
    make_a_and_b
    printf 'not zstd' > "$tmp/broken.wall"
    merge_fails_with "cannot decompress" a.wall broken.wall
    cut_off=$(zstd -dcq "$tmp/b.wall" | head -n 3)
    for content in 'not json' '' "$cut_off"; do
        printf '%s' "$content" | zstd -qf -o "$tmp/broken.wall"
        merge_fails_with "not a complete manifest" a.wall broken.wall
    done
}
