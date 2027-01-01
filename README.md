# rocks-security-manifest

This repository has the script which generates the security manifest required by rocks
maintained under the [OCI-Factory](https://github.com/canonical/oci-factory). For details, see
https://github.com/canonical/oci-factory/blob/main/IMAGE_MAINTAINER_AGREEMENT.md#enable-security-monitoring


To include the security manifest in your rock, add this part under `parts` in `rockcraft.yaml`:
```
  deb-security-manifest:
    plugin: make
    source: https://github.com/canonical/rocks-security-manifest
    source-type: git
    source-tag: v1
    override-prime: gen_manifest
```

`gen_manifest` writes the security manifest to `/usr/share/rocks/dpkg.query`. The file lists
packages from the dpkg database, `.deb` files from `stage-packages`, and chisel manifests.
A rock doesn't need all three sources. The build fails if a source is there but can't be
read, or if another part stages its own `dpkg.query`.

If you change other parts after a build, run `rockcraft clean deb-security-manifest` before
packing again. Otherwise rockcraft reuses the old security manifest.

## Versions

- `v1` and `v1.0` move to the latest compatible release, so rocks pick up fixes on
  their next clean build.
- `v1.0.0` never moves.

## Rocks with several parts

Chisel writes a separate manifest for each part, and only if the part includes
`base-files_chisel`. Add that slice to every part which installs slices, or its
packages won't be listed.

These manifests all have the same path, which rockcraft doesn't allow. Exclude the
manifest in each part which has one:
```
  openssl:
    plugin: nil
    stage-packages:
      - openssl_bins
      - base-files_chisel
    stage:
      - -var/lib/chisel/manifest.wall
```

`gen_manifest` still finds the chisel manifest of each part, and merges them into one
`/var/lib/chisel/manifest.wall` for the rock.
