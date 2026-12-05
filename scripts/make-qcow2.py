#!/usr/bin/env python3
"""Package the raw disk images as qcow2 disks. Runs inside the builder
container (called by scripts/build.sh for platforms with FORMAT=qcow2).

Usage: scripts/make-qcow2.py <template> <platform> <outdir>

  <outdir>/<image>-<platform>.img       (disk 1: ESP + Btrfs)
  <outdir>/<image>-<platform>-swap.img  (disk 2: swap)
    -> <outdir>/<prefix>-<image>-<platform>.qcow2       (compressed)
    -> <outdir>/<prefix>-<image>-<platform>-swap.qcow2  (compressed)
       + a .sha256 file for each
  <outdir>/<image>-<platform>.contents.json (build step 79-contents.sh)
    -> <outdir>/<prefix>-<image>-<platform>.manifest.json (+ product
       version, file names)

The disks carry no settings or version (unlike an OVF): the VM gets its
settings from its cloud-init drive, and the image's release file names the
build ID (platforms/qemu/debian/steps/10-vapp-seed.sh).
"""

import importlib.util
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent

# Shared helpers (settings, checksums, product version) from make-ova.py;
# no __pycache__ (the builder runs as root in the source tree).
sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("make_ova", REPO / "scripts" / "make-ova.py")
make_ova = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(make_ova)
log, die, sha256 = make_ova.log, make_ova.die, make_ova.sha256


def output_names(env, platform):
    prefix = env.get("OVA_PREFIX", "")
    base = f"{prefix + '-' if prefix else ''}{env['IMAGE_NAME']}-{platform}"
    return f"{base}.qcow2", f"{base}-swap.qcow2", f"{base}.manifest.json"


def convert(src, dst):
    """Compressed qcow2 (zlib clusters; hosts read them as they are or
    expand them on import). Written next to dst, then moved into place."""
    fd, tmp = tempfile.mkstemp(prefix=".make-qcow2-", dir=dst.parent)
    os.close(fd)
    try:
        subprocess.run(["qemu-img", "convert", "-c", "-O", "qcow2", "-o", "compat=1.1",
                        str(src), tmp], check=True)
        # The images must be equal, cluster for cluster, to what was built.
        subprocess.run(["qemu-img", "compare", "-q", "-f", "raw", "-F", "qcow2",
                        str(src), tmp], check=True)
        os.chmod(tmp, 0o644)
        os.replace(tmp, dst)
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)
    (dst.parent / f"{dst.name}.sha256").write_text(f"{sha256(dst)}  {dst.name}\n")
    log(f"qcow2: {dst.name} ({dst.stat().st_size / 1024**2:.0f} MiB)")


def main():
    if len(sys.argv) != 4:
        die("usage: make-qcow2.py <template> <platform> <outdir>")
    template, platform, outdir = sys.argv[1], sys.argv[2], Path(sys.argv[3]).resolve()
    env = make_ova.load_settings(template, platform)

    img = outdir / env["IMAGE_FILE"]
    swap_img = outdir / env["SWAP_IMAGE_FILE"]
    for p, gb in ((img, int(env["DISK_GB"])), (swap_img, int(env["SWAP_GB"]))):
        if not p.is_file():
            die(f"no image {p}")
        # They can come from an earlier run when a release repackages them.
        if p.stat().st_size != gb * 1024**3:
            die(f"{p.name} is {p.stat().st_size} bytes, the settings say {gb} GiB")

    disk, swap, manifest_name = output_names(env, platform)
    convert(img, outdir / disk)
    convert(swap_img, outdir / swap)

    contents = img.with_name(img.name[:-len(".img")] + ".contents.json")
    if not contents.is_file():
        die(f"no {contents.name} (build step 79-contents.sh)")
    data = json.loads(contents.read_text())
    manifest = {"template": data.pop("template"), "platform": platform,
                "version": make_ova.product_version(env),
                "files": [disk, swap], "build_id": env.get("ID", ""), **data}
    (outdir / manifest_name).write_text(json.dumps(manifest, indent=2) + "\n")
    log(f"manifest: {manifest_name}")
    log(f"product: {make_ova.product_name(env)} {make_ova.product_version(env)}")


if __name__ == "__main__":
    main()
