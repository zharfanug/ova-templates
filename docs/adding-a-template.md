# Adding a template

## Layout

| Path | Content |
|---|---|
| `templates/<name>.env` | one template: OS, version, roles, platforms, disk, virtual hardware |
| `os/<os>/<ver>/vars.env` | release settings (Debian: `SUITE`, mirrors) |
| `common/packages.list` | the tools every template has, whatever the OS ([`packages.md`](packages.md)) |
| `os/<os>/<ver>/packages.list` | what that release needs on top of the common list |
| `os/<os>/steps/NN-*.sh` | build steps for the OS, run in order |
| `os/<os>/rootfs/` | files copied into every image of that OS |
| `os/<os>/contents.py` | reads OS release, kernel and core package versions from a finished image (release manifest, [`releases.md`](releases.md)) |
| `platforms/<platform>/platform.env` | `FORMAT`: `ova` or `qcow2` |
| `platforms/<platform>/ovf/` | OVF descriptor template and hardware settings (OVA only) |
| `platforms/<platform>/<os>/vars.env`, `packages.list`, `steps/` | what the platform adds for that OS (guest agent, first-boot setup) |
| `platforms/<platform>/rootfs/` | files the platform adds |
| `roles/<role>/<os>/` | what a role adds: `packages.list`, `rootfs/`, `apt-sources.sh`, `steps/`, `checks.sh`, `manifest.list` (below; example: `roles/docker/`) |

File overlays are copied in this order, later ones win: `common/rootfs`,
`os/<os>/rootfs`, `platforms/<platform>/rootfs`, then each role's
`roles/<role>/<os>/rootfs`. Files become root:root, 0644 (0755 when
executable in the repository); steps set other modes.

## A new template for an existing OS

1. Copy `templates/debian-13-amd64-efi.env` to the new name. The name
   is `<os>-<ver>[-<role>...]-<arch>-<firmware>` and must match the
   values inside:

   ```sh
   OS=debian
   VER=13
   ARCH=amd64
   FIRMWARE=efi
   ROLES="docker"          # space-separated, applied in order
   PLATFORMS="vmware qemu"
   DISK_GB=50              # disk 1: ESP + Btrfs (GiB)
   SWAP_GB=2               # disk 2: swap (GiB)
   ESP_MIB=512
   CPUS=2
   MEMORY_MB=2048
   ```

2. For each new role, add what it needs under `roles/<role>/<os>/`:

   | File | Used by | For |
   |---|---|---|
   | `packages.list` | `30-packages` | packages, installed with the common and OS lists |
   | `apt-sources.sh` | `30-packages`, before `apt-get update` | an extra apt repository and its key |
   | `rootfs/` | `50-rootfs` | files, laid over the base (replace a base file by path, e.g. `etc/nftables.d/std-forward.nft`) |
   | `steps/NN-*.sh` | `77-roles` | commands in the image (enable services, file modes) |
   | `checks.sh` | `80-checks` (sourced) | build checks with `need`; list them in [`checks.md`](checks.md) |
   | `manifest.list` | `79-contents` | the role's core packages, whose versions go into the release manifest and `CHANGELOG.md` ([`releases.md`](releases.md)) |

   The admin account joins every group named in
   `rootfs/etc/vapp-seed/admin-groups.d/<file>` (one per line).
   Add `docs/roles/<role>.md`.
3. Build: `scripts/build.sh <name>`.

## A new release of an existing OS

Add `os/<os>/<ver>/vars.env` and `packages.list` (start from the
previous release), then a template for it. Check the build checks in
`os/<os>/steps/80-checks.sh` for release-specific paths.

## A new platform

Add `platforms/<platform>/` with `platform.env` (`FORMAT=ova` or
`qcow2`), an OVF template (`ovf/`, OVA only), the platform's packages and
steps per OS (`<os>/`), and its files (`rootfs/`). Then list the platform
in the template's `PLATFORMS`. `scripts/make-ova.py` validates every
descriptor against the DMTF OVF schema. The platform step tells
`vapp-seed` where the VM settings come from (`/etc/vapp-seed/source`:
`ovf-env` or `cidata`).

## Build checks

Every setting the image depends on gets a check in
`os/<os>/steps/80-checks.sh` (`need "<what>" <command>`): the build
fails at the first missing one, with `need: <what>` at the end of
`logs/<ID>/image-<platform>.log`.
