# Add-on: devops

A post-deploy script that turns a VM deployed from
`debian-13-docker-amd64-efi` into a desktop VM to work from: an XFCE
desktop reached over RDP, CLI tools, and a Python environment with
[crawl4ai](https://github.com/unclecode/crawl4ai) for the admin. It is not
a separate OVA: deploy the Docker template as usual, then run the script
inside the VM.

Suggested VM size: 4 vCPU, 8 GB memory (the desktop and a headless
browser need more than the template's default).

## Install

As the admin, in an SSH session. The version installed is the tag in the
URL; use the release the VM was deployed from (`cat /etc/zn-release`) or
any later one:

```sh
curl -fsSLO https://raw.githubusercontent.com/zharfanug/ova-templates/vX.Y.Z/extras/devops/debian/install.sh
sudo bash install.sh
```

- The script is self-contained: it downloads nothing else from this
  repository. It needs internet access (Debian mirrors, PyPI, the
  browser and CLI tool downloads).
- It refuses to run on any other template, and as root directly: it must
  be started with `sudo` by the admin, whose home gets the user parts.
- It takes 10 to 20 minutes and ends with a list of checks; any failure
  makes it exit non-zero. Everything is logged to
  `/var/log/zn-devops-install.log` (root only).
- Running it again is safe: it repairs the configuration and upgrades
  the Python packages.
- There is no uninstall: deploy a fresh VM, or take a snapshot before
  installing and go back to it.

## What it installs

System:

| Item | Details |
|---|---|
| Desktop | XFCE (`xfce4`, `xfce4-terminal`, `thunar`), `firefox-esr`. The VM boots to a graphical login (LightDM) on the console, no automatic login. |
| RDP | `xrdp` with `xorgxrdp` on port 3389, XFCE session. TLS 1.2 / 1.3 only, with a key and certificate made for this VM at install (`/etc/xrdp/zn-cert.pem`). Clipboard (text and files) on; sound and drive redirection off. `root` cannot log in. |
| CLI tools | `git`, `ansible`, `jq`, `rsync`, `openssh-client` and other CLI tools for the admin |
| Browser libraries | the system libraries the headless Chromium needs (`playwright install-deps chromium`) |
| fail2ban | jail `xrdp`: failed RDP logins are banned like failed SSH logins (every port, 1 hour, escalating up to 7 days) |

For the admin:

| Item | Details |
|---|---|
| `~/.venv` | Python virtual environment with `crawl4ai` (without the optional `[all]` extras) and its Chromium (in `~/.cache/ms-playwright`) |
| `~/.bashrc` | a block between `# >>> devops add-on >>>` and `# <<< devops add-on <<<`: `~/.venv/bin` and `~/.local/bin` first in `PATH`, `TMPDIR=~/.cache/tmp` (`/tmp` is `noexec`) |
| Groups | `docker` (already set by the template) |

`sudo` is unchanged: it still asks for the admin's password.

## Connecting

Any RDP client (Windows Remote Desktop, Remmina, FreeRDP) to
`<vm>:3389`, with the admin's user name and password. The firewall
already allows the port. The certificate is self-signed: check its
fingerprint once on the VM and accept it in the client:

```sh
openssl x509 -in /etc/xrdp/zn-cert.pem -noout -fingerprint -sha256
```

Five failed logins within 10 minutes ban the client's address on every
port, SSH included. To lift a ban from the VM console:
`sudo fail2ban-client set xrdp unbanip <address>`.

## Integrity checks and auditing

No hardening is added or removed. The admin's home is not watched by
AIDE apart from `~/.ssh` and the shell start-up files, so the venv,
browser caches and desktop settings change freely. The install's own
changes (packages, `/etc` files, `~/.bashrc`) are accepted into the AIDE
baseline at the end (`aide-accept`), so the next daily check is quiet.
[watched-paths.md](../watched-paths.md) lists what is watched.
