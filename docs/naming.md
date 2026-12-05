# Naming

## Files

```
[<prefix>-]<os>-<ver>[-<role>...]-<arch>-efi-vmware.ova          VMware
[<prefix>-]<os>-<ver>[-<role>...]-<arch>-efi-qemu.qcow2          QEMU / Proxmox: disk 1
[<prefix>-]<os>-<ver>[-<role>...]-<arch>-efi-qemu-swap.qcow2     QEMU / Proxmox: disk 2 (swap)
```

| Part | Example | From |
|---|---|---|
| prefix | `zn` | `OVA_PREFIX` in `.env` (default `zn`; `""` = no prefix) |
| os, ver | `debian-13` | template |
| role | `docker` | template `ROLES` (none for the base image) |
| arch | `amd64` | template |
| firmware | `efi` | template (UEFI only) |
| platform | `vmware`, `qemu` | the platform the image is built for ([VMware](platforms/vmware.md), [QEMU / Proxmox](platforms/qemu.md)) |

Examples: `zn-debian-13-amd64-efi-vmware.ova`,
`zn-debian-13-docker-amd64-efi-qemu.qcow2`.

One image is built per platform: the image content differs (guest agent,
where the VM settings come from), not only the virtual hardware.

Next to each OVA: `<name>.ova.sha256` (checksum) and `<name>.ovf` (the
descriptor, for inspection); next to each qcow2 disk its `.sha256`. Each
platform's files have a `<name>.manifest.json` ([`releases.md`](releases.md)).

## Templates

A template is `templates/<os>-<ver>[-<role>...]-<arch>-<firmware>.env`.
The file name must match its values (the build stops otherwise). See
[`adding-a-template.md`](adding-a-template.md).

## Product information

Shown when the OVA is imported (VMware; `.env`, see
[`building.md`](building.md#settings-env)):

| Field | Default | Example |
|---|---|---|
| Product | `ZN {os} {ver} {role} Template` | `ZN Debian 13 Template` |
| Version | `1.0.0.{timestamp}` | `1.0.0.202611101613` (build start) |
| Vendor | `zharfanug` | |

## Inside the VM

| Item | Value |
|---|---|
| Host name in the image | `<os>-<ver>-template`, e.g. `debian-13-template`; replaced at first boot by `vm_hostname` |
| Admin account | `vm_username` (default `admin`, `DEFAULT_USERNAME`) |
| Domain | `vm_domain` (default `example.com`, `DEFAULT_DOMAIN`) |
