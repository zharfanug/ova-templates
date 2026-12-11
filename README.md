# OVA Templates

Hardened virtual machine templates for VMware (OVA) and QEMU / Proxmox VE
(qcow2), built from scratch with plain scripts (no installer, no ovftool).

## Templates

| Template | Platforms | Files |
|---|---|---|
| `debian-13-amd64-efi` | vmware, qemu | `zn-debian-13-amd64-efi-vmware.ova`, `zn-debian-13-amd64-efi-qemu.qcow2` (+ `-qemu-swap.qcow2`) |
| `debian-13-docker-amd64-efi` | vmware, qemu | `zn-debian-13-docker-amd64-efi-vmware.ova`, `zn-debian-13-docker-amd64-efi-qemu.qcow2` (+ `-qemu-swap.qcow2`) ([Docker Engine](docs/roles/docker.md)) |

Planned: NixOS.

What a deployed VM gets:

- Debian 13 on Btrfs subvolumes with CIS mount options (50 GiB disk) and
  swap on a second disk (2 GiB); both grow with their virtual disk.
- Configured from VM properties at deploy time (VMware vApp properties,
  Proxmox Cloud-Init options): host name, domain, time zone, admin
  account, password, SSH keys, machine identity.
- SSH on port 10022, keys only, hybrid post-quantum only (ML-KEM + ML-DSA,
  OpenSSH 10.6 from Debian backports); firewall (nftables) and fail2ban.
- CIS hardening: kernel and network settings, password rules, lockout,
  sudo logging, umask 027, AppArmor, GRUB password.
- auditd with locked CIS rules, AIDE file integrity checks, sysstat
  history, log rotation.
- Daily automatic security updates (Debian-Security, no automatic
  reboot) and authenticated time (chrony with NTS).
- Releases with signed build provenance (`gh attestation verify`).

## Building

Requirements: Linux host with Docker (the builder runs in a privileged
container because it needs loop devices, `mount` and `chroot`).

```sh
cp .env.example .env        # optional: branding and defaults
scripts/build.sh debian-13-amd64-efi            # every platform (vmware, qemu)
scripts/build.sh debian-13-amd64-efi qemu       # one platform
```

Output goes to `build/<ID>/`, logs to `logs/<ID>/`, where `<ID>` is the
build start time (`YYYYMMDDhhmm`).

## Documentation

| Topic | |
|---|---|
| Building, settings | [`docs/building.md`](docs/building.md) |
| File and product names | [`docs/naming.md`](docs/naming.md) |
| Adding templates, roles, platforms | [`docs/adding-a-template.md`](docs/adding-a-template.md) |
| Importing into vCenter / ESXi, VM properties | [`docs/platforms/vmware.md`](docs/platforms/vmware.md) |
| Importing into Proxmox VE / QEMU, Cloud-Init settings | [`docs/platforms/qemu.md`](docs/platforms/qemu.md) |
| First boot, changing properties later | [`docs/first-boot.md`](docs/first-boot.md) |
| Debian specifics | [`docs/os/debian.md`](docs/os/debian.md) |
| Disk layout, growing, adding disks | [`docs/disk-layout.md`](docs/disk-layout.md) |
| What the build checks in every image | [`docs/checks.md`](docs/checks.md) |
| Releases, manifests, version in a VM | [`docs/releases.md`](docs/releases.md), [`CHANGELOG.md`](CHANGELOG.md) |
| Installed packages | [`docs/packages.md`](docs/packages.md) |
| Networking | [`docs/network.md`](docs/network.md) |
| SSH, login banners | [`docs/ssh.md`](docs/ssh.md) |
| Firewall, fail2ban | [`docs/firewall.md`](docs/firewall.md) |
| Hardening (CIS) | [`docs/hardening.md`](docs/hardening.md) |
| Auditing (auditd) | [`docs/auditing.md`](docs/auditing.md) |
| File integrity (AIDE) | [`docs/integrity.md`](docs/integrity.md) |
| What AIDE and auditd watch, per path | [`docs/watched-paths.md`](docs/watched-paths.md) |
| Logs, performance history | [`docs/logs.md`](docs/logs.md) |
| Role: Docker | [`docs/roles/docker.md`](docs/roles/docker.md) |
| Add-on: devops desktop (post-deploy, Docker template) | [`docs/extras/devops.md`](docs/extras/devops.md) |
| Add-on: VS Code Remote-SSH access (post-deploy, any template) | [`docs/extras/vscode-remote.md`](docs/extras/vscode-remote.md) |

## License

[GNU AGPL-3.0](LICENSE)
