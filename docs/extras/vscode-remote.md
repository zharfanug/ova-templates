# Add-on: vscode-remote

A post-deploy script that lets [VS Code Remote-SSH](https://code.visualstudio.com/docs/remote/ssh)
connect to a VM deployed from any of the templates, for example from a
[devops](devops.md) VM or from your workstation.

The templates turn all SSH forwarding off ([ssh.md](../ssh.md),
`DisableForwarding yes`). Remote-SSH starts a server in the admin's home
on the VM (`~/.vscode-server`) and reaches it through an SSH tunnel, so
without forwarding it fails with *"administratively prohibited: open
failed"* / *"TCP port forwarding appears to be disabled"*. This add-on
allows exactly that tunnel and nothing more.

## Install

As the admin, on the VM VS Code should connect **to** (nothing is needed
on the VM or workstation VS Code runs on). The version installed is the
tag in the URL:

```sh
curl -fsSLO https://raw.githubusercontent.com/zharfanug/ova-templates/vX.Y.Z/extras/vscode-remote/debian/install.sh
sudo bash install.sh
```

It takes a few seconds, ends with a list of checks (any failure makes it
exit non-zero) and logs to `/var/log/zn-vscode-remote-install.log` (root
only). Running it again is safe.

## What it changes

One SSH drop-in, `/etc/ssh/sshd_config.d/05-vscode-remote.conf` (mode
0600). It is read before the CIS drop-in (`20-cis.conf`), and sshd uses
the first value it reads:

| Setting | Value | Effect |
|---|---|---|
| `DisableForwarding` | `no` | lifts the template's blanket ban, the lines below decide |
| `AllowTcpForwarding` | `local` | `ssh -L` / `-D` allowed, `ssh -R` (remote forwarding) refused |
| `PermitOpen` | `127.0.0.1:* localhost:*` | tunnels may only reach this VM itself: it cannot be used as a jump host to other machines |
| `AllowAgentForwarding`, `AllowStreamLocalForwarding`, `X11Forwarding`, `PermitTunnel` | `no` | stay off |

Everything else (keys only, port 10022, allowed groups, fail2ban) is
unchanged. VS Code's own port forwarding (a web app running on the VM,
opened on your machine) works too, since it also targets the VM itself.

## Connecting

In VS Code: *Remote-SSH: Connect to Host…* with an `~/.ssh/config` entry
on the machine VS Code runs on:

```
Host myvm
  HostName myvm.example.com
  Port 10022
  User admin
  IdentityFile ~/.ssh/id_mldsa44_ed25519
```

Remote-SSH uses your computer's own `ssh`, which must be OpenSSH 10.6 or
newer: the VM accepts post-quantum SSH only ([`ssh.md`](../ssh.md#post-quantum-ssh)).

The key must be in the VM's `vm_ssh_key` property (or in the admin's
`~/.ssh/authorized_keys`).

## Integrity checks and auditing

The new drop-in is accepted into the AIDE baseline at the end of the
install (`aide-accept`); `/etc/ssh` stays watched, so any later change to
it is reported. The VS Code server lives in `~/.vscode-server`, which AIDE
does not watch.

auditd records file permission changes made by logged-in users
(`perm_mod`). When VS Code installs or updates its server on the VM
(once per VS Code version), unpacking it records a few thousand such
events in about a minute; while you work there is no steady stream of
events.

## Undo

```sh
sudo rm /etc/ssh/sshd_config.d/05-vscode-remote.conf
sudo systemctl reload ssh
sudo aide-accept
```
