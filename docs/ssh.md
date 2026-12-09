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
- Strong algorithms only: no CBC ciphers, no SHA-1, UMAC or MD5 MACs, no
  SHA-1 key exchange. Very old clients fail with "Unable to negotiate".
- Dead connections are dropped after about 15 minutes without an answer
  (`ClientAliveInterval 300`, `ClientAliveCountMax 3`).

Settings are drop-ins in `/etc/ssh/sshd_config.d/` (mode 0600). Debian's
`sshd_config` reads them first, and the first value read wins, so a
change goes into a drop-in, not into `sshd_config`. Test with
`sudo sshd -t`, apply with `sudo systemctl restart ssh`.

The image has no SSH host keys; each VM creates its own at first boot
(and again after a machine identity reset).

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
