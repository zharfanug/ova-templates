# Releases

Every build installs the latest packages of the day, so two releases can
differ (a Debian point release, a new kernel, a new Docker Engine) without
any change in this repository. Each release records what is inside:

- [`CHANGELOG.md`](../CHANGELOG.md): every release, newest first;
- the [GitHub release](https://github.com/zharfanug/ova-templates/releases)
  notes: the same text;
- `<name>.manifest.json` attached to the release, one per template and
  platform.

## Release files

| File | |
|---|---|
| `<name>-vmware.ova` | the template for VMware |
| `<name>-vmware.ova.sha256` | checksum of the OVA |
| `<name>-vmware.ovf` | the descriptor inside the OVA, to read without downloading it |
| `<name>-qemu.qcow2`, `<name>-qemu-swap.qcow2` | the template for QEMU / Proxmox: disk 1 (system) and disk 2 (swap), see [`platforms/qemu.md`](platforms/qemu.md) |
| `<name>-qemu.qcow2.sha256`, `<name>-qemu-swap.qcow2.sha256` | their checksums |
| `<name>-<platform>.manifest.json` | what the template contains (below), per platform |

Releases before v1.4.2 got their manifests later, read from their own
OVAs (`build_id` is empty for them).

### Verifying a download

The `.sha256` files catch a damaged download. To check that a file really
comes from this repository's release workflow (from v1.7.0 on), verify its
attestation (signed build provenance; GitHub CLI 2.49 or newer):

```sh
gh attestation verify zn-debian-13-amd64-efi-vmware.ova -R zharfanug/ova-templates
```

It confirms that the file, byte for byte, was produced by
`.github/workflows/release.yml` for a release tag of this repository.
Every OVA, qcow2 disk, descriptor and manifest has one.

Only the releases of the newest two minor versions keep their files
(e.g. all 1.5.x and 1.4.x); older releases are removed. Their tags and
`CHANGELOG.md` entries stay, so any version can still be built from its
tag ([`building.md`](building.md)).

## Manifest

```json
{
  "template": "debian-13-docker-amd64-efi",
  "platform": "vmware",
  "version": "1.4.1",
  "ova": "zn-debian-13-docker-amd64-efi-vmware.ova",
  "build_id": "202611141630",
  "os": { "id": "debian", "name": "Debian GNU/Linux", "version": "13.7", "codename": "trixie" },
  "kernel": "6.12.117+deb13-amd64",
  "core": {
    "docker-ce": "5:29.9.3-1~debian.13~trixie",
    "containerd.io": "2.4.2-4~debian.13~trixie",
    "docker-buildx-plugin": "0.39.0-1~debian.13~trixie",
    "docker-compose-plugin": "5.7.1-1~debian.13~trixie"
  }
}
```

| Field | |
|---|---|
| `template`, `platform`, `version` | template name, platform (`vmware`, `qemu`; missing before the qemu platform = `vmware`), product version |
| `ova` / `files` | the OVA (vmware) / the two qcow2 disks (qemu) |
| `build_id` | build start time (`YYYYMMDDhhmm`) of the tested build the release repackages |
| `target_version` | the version baked into the image (`/etc/zn-release`); equals `version` in a release |
| `os` | from the image's `/etc/os-release`; `version` is the point release (`/etc/debian_version` on Debian) |
| `kernel` | the kernel installed in the image |
| `core` | package versions of the role's core packages (`roles/<role>/<os>/manifest.list`); empty without a role |

How it is made: build step `os/<os>/steps/79-contents.sh` reads the
finished image (`os/<os>/contents.py`) into
`build/<ID>/<image>.contents.json`, next to the image, not inside it.
`scripts/make-ova.py` (vmware) and `scripts/make-qcow2.py` (qemu) add the
product version and write `<name>.manifest.json` beside the OVA / disks,
at the build and again when a release repackages the build. Release notes come from
`scripts/release-notes.py`, `CHANGELOG.md` from `scripts/changelog.py`.

## Version in a deployed VM

Every build is made for a **target version**, the release it is meant to
become, and bakes it into the image together with its build ID
(`/etc/zn-release`, `/etc/<OVA_PREFIX>-release`; both platforms):

```sh
$ cat /etc/zn-release
ZN_TEMPLATE="debian-13-docker-amd64-efi"
ZN_VERSION="1.5.3"
ZN_BUILD="202701010300"
```

The target version is the latest release tag + 1 patch (after v1.5.2:
1.5.3), or `TARGET_VERSION` when set (for a minor or major release, e.g.
`TARGET_VERSION=1.6.0`; the build workflow takes it as an input). It does
not change when a build or its tests fail: every build until v1.5.3 is
released targets 1.5.3. A release can only use that version (below), so
the released disks always name their own release, and the release notes
and manifests (`build_id`, `target_version`) tell which build it is. A
build without release tags (and no `TARGET_VERSION`) has no `ZN_VERSION`
line.

## Making a release

A tag `vX.Y.Z` on the tested commit starts the release workflow: it
repackages the tested build with version X.Y.Z (refused unless X.Y.Z is
the build's target version), attests every file (above), attaches the
OVAs, their checksums, descriptors and manifests, and writes the notes. Then add the
release to `CHANGELOG.md` (the tag stays on the tested commit, so this is a
separate commit; `.md` changes start no build):

```sh
python3 scripts/changelog.py vX.Y.Z    # needs gh with access to the repository
```
