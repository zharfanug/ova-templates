# Hardening

The image follows the CIS Debian benchmark where it doesn't get in the way
of day-to-day administration. Deviations are listed.

| Area | Setting | File | Deviation from CIS |
|---|---|---|---|
| Network | no IP forwarding, ICMP redirects and source routing off, reverse-path filter, martians logged, SYN cookies; IPv6 off ([`network.md`](network.md)) | `/etc/sysctl.d/60-cis.conf` | role docker: IP forwarding on (`70-docker.conf`, [`roles/docker.md`](roles/docker.md)) |
| ptrace | users can only trace their own child processes | `/etc/sysctl.d/60-cis.conf` | |
| Kernel self-protection | kernel addresses hidden (`kptr_restrict 2`), no runtime kernel replacement (`kexec_load_disabled`), magic SysRq off, hardened BPF JIT, no TTY line-discipline autoload | `/etc/sysctl.d/60-cis.conf` | unprivileged user namespaces stay allowed (rootless containers, Chromium sandbox) |
| Core dumps | off | `/etc/security/limits.d/50-coredump.conf`, `fs.suid_dumpable` | |
| Kernel modules | `cramfs freevxfs hfs hfsplus jffs2 squashfs udf usb-storage`, the network protocols `dccp sctp rds tipc` and `firewire-core thunderbolt` can't be loaded | `/etc/modprobe.d/60-cis-blacklist.conf` | |
| cron | only root may use `crontab` (others: `sudo crontab`); cron files root only | `/etc/cron.allow` | |
| Passwords | at least 14 characters, all 4 classes, no more than 3 repeated or sequential characters, no dictionary words; the last 24 can't be reused | `/etc/security/pwquality.conf.d/50-cis.conf`, PAM | no expiry |
| Lockout | 5 failed password logins lock the account for 15 minutes | `/etc/security/faillock.conf` | |
| `su` | only members of `sudo` | `/etc/pam.d/su` | CIS wants a dedicated empty group |
| sudo | logged to `/var/log/sudo.log`, runs in a pseudo-terminal, asks again after 60 minutes | `/etc/sudoers.d/50-cis` | CIS wants ≤ 15 minutes |
| Idle shells | logged out after 60 minutes (`TMOUT`, read-only) | `/etc/profile.d/50-tmout.sh` | CIS wants ≤ 15 minutes |
| umask | 027 for every login and root session (below) | `/etc/login.defs`, PAM | |
| Kernel | auditing from boot, AppArmor | `/etc/default/grub.d/60-cis.cfg` | |
| AppArmor | Debian's profiles in their default modes | | enforcement not forced |
| GRUB | password for editing boot entries and the GRUB console (below) | `/etc/grub.d/01_password` | |
| journald | audit records not copied into the journal | `/etc/systemd/journald.conf.d/50-no-audit.conf` | |
| Updates | security updates installed daily, automatically (Debian-Security only; no automatic reboot) | `/etc/apt/apt.conf.d/52zn-unattended-upgrades` | |
| Time | authenticated time (NTS) from 4 public servers; at least 2 must agree | `/etc/chrony/chrony.conf` | |

Password rules apply when a password is changed inside the VM (`passwd`).
Passwords are stored as yescrypt hashes, `vm_password` included.
The `vm_password` property is not checked. The lockout applies to
password logins only (console, `sudo`, `su`); SSH uses keys. To unlock an
account early:

```sh
sudo faillock --user <user> --reset
```

## umask 027

Files and directories created in a login or root session (`sudo`,
`sudo -i`) are not readable by other users: new files get 640, new
directories 750. Services keep the systemd default 022, and package
files keep their modes.

This can surprise when root creates something meant to be shared:

- apt keys copied into `/etc/apt/keyrings/` are ignored (`_apt` can't
  read them);
- software installed by hand into `/usr/local` or `/opt` gives other
  users "Permission denied";
- configuration created for a service that runs as its own user is
  unreadable to it.

Set the mode explicitly in those cases: `sudo install -m 0644 <src>
<dest>`, `chmod 644`, or `umask 022` at the top of a deployment script.

## GRUB password

Booting needs no password. Editing a boot entry or opening the GRUB
console asks for user `root` and a password: the last 12 characters of
the VM's `vm_uuid` property ([`first-boot.md`](first-boot.md)). It is set
at first boot and again whenever `vm_uuid` changes. Anyone who can read
the VM's properties can read it.

## Automatic security updates

Every day (`apt-daily-upgrade.timer`, around 06:00 local time)
`unattended-upgrades` installs pending updates from **Debian-Security**
only. Not automatic: Debian point updates, backports (OpenSSH, see
[`ssh.md`](ssh.md)), third-party repositories such as Docker's
([`roles/docker.md`](roles/docker.md)); update those with
`sudo apt update && sudo apt upgrade`. The file integrity baseline
follows package changes automatically ([`integrity.md`](integrity.md)).

The VM never reboots by itself. After a kernel or library update,
`/var/run/reboot-required` exists until the next reboot:

```sh
cat /var/run/reboot-required.pkgs 2>/dev/null   # what asks for it
sudo less /var/log/unattended-upgrades/unattended-upgrades.log
```

## Time (NTS)

chrony keeps the clock with NTS (authenticated NTP, RFC 8915) from
`time.cloudflare.com`, `nts.netnod.se`, `ptbtime1.ptb.de` and
`ptbtime2.ptb.de`; the clock is only adjusted when at least two of them
agree. NTS needs outbound TCP 4460 (key exchange) and UDP 123. In a
network that blocks them, add the site's NTP servers:

```sh
echo "server ntp1.example.com iburst" | sudo tee /etc/chrony/sources.d/site.sources
sudo chronyc reload sources
chronyc -N sources            # '*' marks the source in use
sudo chronyc -N authdata      # NTS: mode NTS, cookies > 0
```

