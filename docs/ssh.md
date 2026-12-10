# SSH and login

## SSH

```sh
ssh -p 10022 admin@<vm>
```

- **Port 10022** only; port 22 is not used
  (`/etc/ssh/sshd_config.d/port.conf`).
- **Keys only.** The keys come from the `vm_ssh_key` property (see
  [`first-boot.md`](first-boot.md)); keys added to `~/.ssh/authorized_keys`
  by hand are kept. The admin password works on the console and for
  `sudo`, never over SSH.
- **Only members of group `sudo` or `ssh`** may log in
  (`AllowGroups sudo ssh`). The admin is in both. To let another user
  log in without sudo rights:

  ```sh
  sudo usermod -aG ssh <user>
  ```

- Root login is refused (root is locked anyway).
- No forwarding: `ssh -L`, `-R`, `-D`, `-W` and agent / X11 forwarding are
  refused ("administratively prohibited"). VS Code Remote-SSH needs local
  forwarding to the VM itself: the [vscode-remote add-on](extras/vscode-remote.md)
  allows just that.
- **Post-quantum only** (see [below](#post-quantum-ssh)): your SSH client
  must be OpenSSH 10.6 or newer, and your key must be an
  `ssh-mldsa44-ed25519` key.
- Dead connections are dropped after about 15 minutes without an answer
  (`ClientAliveInterval 300`, `ClientAliveCountMax 3`).

Settings are drop-ins in `/etc/ssh/sshd_config.d/` (mode 0600). Debian's
`sshd_config` reads them first, and the first value read wins, so a
change goes into a drop-in, not into `sshd_config`. Test with
`sudo sshd -t`, apply with `sudo systemctl restart ssh`.

The image has no SSH host keys; each VM creates its own at first boot
(and again after a machine identity reset): one `ssh-mldsa44-ed25519` key,
`/etc/ssh/ssh_host_mldsa44_ed25519_key`.

## Post-quantum SSH

SSH accepts **hybrid post-quantum** cryptography only. Hybrid means each
step uses a classical and a post-quantum algorithm together, and an
attacker has to break both:

| Step | Allowed | Combines |
|---|---|---|
| Key exchange (session keys) | `mlkem768x25519-sha256` | ML-KEM-768 + X25519 |
| Host key (the VM proves who it is) | `ssh-mldsa44-ed25519` | ML-DSA-44 + Ed25519 |
| Your key (you prove who you are) | `ssh-mldsa44-ed25519` | ML-DSA-44 + Ed25519 |
| Ciphers | `chacha20-poly1305@openssh.com`, `aes256-gcm@openssh.com` | |

RSA, ECDSA and plain Ed25519 keys, and every classical key exchange, are
refused. A client that can't do this fails with "Unable to negotiate" or
"Permission denied (publickey)".

**Your client** needs OpenSSH 10.6 or newer (`ssh -V`). On Debian 13
(OpenSSH 10.0) install it from backports, OpenSSH only:

```sh
printf 'Types: deb\nURIs: https://deb.debian.org/debian\nSuites: trixie-backports\nComponents: main\nSigned-By: /usr/share/keyrings/debian-archive-keyring.gpg\n' \
  | sudo tee /etc/apt/sources.list.d/backports.sources
sudo apt update && sudo apt install -t trixie-backports openssh-client
```

**Your key:**

```sh
ssh-keygen -t mldsa44-ed25519 -a 100 -C "you@laptop"
```

Put the whole `~/.ssh/id_mldsa44_ed25519.pub` line into `vm_ssh_key`
when you deploy (or into `~/.ssh/authorized_keys` on the VM). Check a
connection with `ssh -v`: it shows `kex: algorithm: mlkem768x25519-sha256`.

**On the VM**, OpenSSH comes from Debian backports (Debian 13 itself has
10.0, without post-quantum signatures): `openssh-server`,
`openssh-client`, `openssh-sftp-server` and `openssh-common` are pinned to
`trixie-backports` in `/etc/apt/preferences.d/openssh-backports.pref`
and get their updates from there. No other package comes from backports.

## Login banners

| When | Shown | File |
|---|---|---|
| Console, before login | host name, terminal, date + warning | `/etc/issue` |
| SSH, before authentication | warning | `/etc/issue.net` |

The static MOTD (`/etc/motd`, `/etc/update-motd.d/`) is empty.

## Login summary (zn-motd)

Every interactive login on a terminal (console, SSH, `sudo -i`) shows a
system summary: system information, resource usage, services, active
logins, pending reboot. It is [zn-motd](https://github.com/zharfanug/zn-motd),
the latest release at build time (checked against the release's
SHA-256), installed like its own installer does as root:

| Path | |
|---|---|
| `/opt/zn-motd/bin/zn-motd` | the program |
| `/usr/local/bin/zn-motd` | the command (`zn-motd` shows the summary on demand, `zn-motd --help`) |
| `/usr/local/bin/motd` | the same command under its short name |
| `/opt/zn-motd/conf/zn-motd.conf` | settings: sections, hidden services, usage thresholds, public IP lookup, update check (kept on update) |
| `/etc/profile.d/zn-motd.sh` | login hook written by zn-motd: starts it as a separate process, so nothing in it can end the login shell |

Once a day per user it looks up the VM's public IP address
(`ifconfig.co`) and checks for a newer zn-motd version (GitHub), 3
seconds each. Without internet access a login can therefore take a few
seconds longer; `public_ip=no` and `update_check=no` in the settings
turn the lookups off. `sudo zn-motd -U` installs a newer version.

Not shown for `ssh <vm> <command>`, `scp` and `sftp`.
