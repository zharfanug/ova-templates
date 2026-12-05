# QEMU / KVM (Proxmox VE)

Files: two qcow2 disks per template,
`[<prefix>-]<os>-<ver>[-<role>]-<arch>-efi-qemu.qcow2` (disk 1: system) and
`...-qemu-swap.qcow2` (disk 2: swap), e.g.
`zn-debian-13-amd64-efi-qemu.qcow2` and `zn-debian-13-amd64-efi-qemu-swap.qcow2`,
each with a `.sha256` file.

The image is the same as the [VMware](vmware.md) one except for the
platform layer: the QEMU guest agent instead of VMware Tools, and the VM's
settings come from its **cloud-init drive** instead of vApp properties.
Tested on Proxmox VE 8.4; any QEMU / KVM host that attaches a NoCloud
cloud-init drive (label `cidata`) works the same way.

## Virtual hardware

The qcow2 files hold only the disks; the VM is created on the host. Use:

| Item | Value |
|---|---|
| Machine | `q35` |
| Firmware | UEFI (OVMF), **Secure Boot off**: EFI disk without pre-enrolled keys |
| CPU / memory | as you like; the template defaults are 2 vCPU and 2048 MB (Docker: 4096 MB) |
| Disks | VirtIO SCSI (`virtio-scsi-single`): disk 1 (system, 50 GiB) as `scsi0`, disk 2 (swap, 2 GiB) as `scsi1` |
| Network | VirtIO |
| Cloud-init drive | required (`ide2`), settings below |
| Guest agent | enable it (`agent: 1`): IP addresses in the GUI, clean shutdown, consistent backups |

## Import into Proxmox VE

Copy both files to a storage with the content type **Import**
(Datacenter → Storage → e.g. `local` → Content: add *Import*), for example
`/var/lib/vz/import/` on the node, or upload them in the GUI (storage →
*Import* → *Upload*). Then, on the node:

```sh
qm create 9000 --name web01 --ostype l26 --machine q35 \
  --bios ovmf --efidisk0 local-lvm:1,efitype=4m,pre-enrolled-keys=0 \
  --cores 2 --memory 2048 --scsihw virtio-scsi-single \
  --scsi0 local-lvm:0,import-from=local:import/zn-debian-13-amd64-efi-qemu.qcow2,discard=on,ssd=1,iothread=1 \
  --scsi1 local-lvm:0,import-from=local:import/zn-debian-13-amd64-efi-qemu-swap.qcow2,discard=on,ssd=1,iothread=1 \
  --ide2 local-lvm:cloudinit --boot order=scsi0 \
  --net0 virtio,bridge=vmbr0 --agent enabled=1 \
  --ciuser admin --sshkeys ~/.ssh/authorized_keys --ipconfig0 ip=dhcp
qm start 9000
```

Disks on thin storage (LVM-thin, ZFS, qcow2 on a directory) take well
under 1 GiB after import. To keep a reusable template, convert this VM
(`qm template 9000`) before its first start and clone it: every clone gets
its own identity (below).

Plain QEMU / libvirt: attach both disks (virtio-scsi), boot with OVMF, and
attach a NoCloud seed ISO (label `cidata`, `user-data` and `meta-data`, e.g.
from `cloud-localds`) with the settings below in the same format Proxmox
writes.

## VM settings (Cloud-Init)

Set in the VM's **Cloud-Init** tab (or `qm set`). Proxmox writes them to the
cloud-init drive when the VM starts; the VM reads them on **every boot**,
like the vApp properties on VMware ([`first-boot.md`](../first-boot.md)).
After a change, stop and start the VM (a reboot inside the VM reads the
drive too once Proxmox has regenerated it: *Regenerate Image*).

| Proxmox option | Like vApp | Default | Notes |
|---|---|---|---|
| VM name | `vm_hostname` | — | the host name; a name with dots is split into host name and domain |
| DNS domain (`searchdomain`) | `vm_domain` | the host's search domain, else `example.com` (build setting `DEFAULT_DOMAIN`) | |
| User (`ciuser`) | `vm_username` | `admin` (build setting `DEFAULT_USERNAME`) | not `root` |
| Password (`cipassword`) | `vm_password` | empty → last 12 characters of the SMBIOS UUID | console and `sudo` only; Proxmox stores only a hash |
| SSH public key (`sshkeys`) | `vm_ssh_key` | **required** | one or more keys (SSH is key-only) |
| IP Config (`ipconfig0`) | — | DHCP | `ip=dhcp`, or `ip=192.0.2.10/24,gw=192.0.2.1`; IPv6 is not used (disabled in the image) |
| DNS servers (`nameserver`) | — | the host's | used with a static address (written to `/etc/resolv.conf`); with DHCP the DHCP server's |
| SMBIOS UUID (Options → SMBIOS) | `vm_uuid` | new for every VM and clone | the VM's identity; a new value resets it like a new `vm_uuid` |
| — | `vm_timezone` | `UTC` (build setting `DEFAULT_TIMEZONE`) | Proxmox has no field: use a vendor snippet (below) |

### Time zone

Proxmox has no time zone option. Put a vendor snippet on a storage with
the content type *Snippets* and point the VM at it:

```sh
printf '#cloud-config\ntimezone: Asia/Jakarta\n' > /var/lib/vz/snippets/tz-jakarta.yaml
qm set 9000 --cicustom vendor=local:snippets/tz-jakarta.yaml
```

Only `timezone` is read from it. Changing or removing the snippet changes
the time zone at the next start.

### Identity, GRUB password

The SMBIOS UUID plays the part of `vm_uuid`: Proxmox gives every new VM
and every clone a new one, so a clone of a deployed VM resets its machine
identity at its first start (machine-id, SSH host keys, AIDE baseline;
one automatic reboot), see [`first-boot.md`](../first-boot.md). The GRUB
password is the last 12 characters of the SMBIOS UUID (shown under
Options → SMBIOS settings).

### Version

`/etc/zn-release` names the template, the version the build was made for
and its build ID, baked in at build
([`releases.md`](../releases.md#version-in-a-deployed-vm)):

```sh
$ cat /etc/zn-release
ZN_TEMPLATE="debian-13-amd64-efi"
ZN_VERSION="1.5.3"
ZN_BUILD="202701010300"
```
