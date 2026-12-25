# root-maker — EVILSAAD Ubuntu 24.04 (PRoot)

Lightweight Ubuntu 24.04 LTS environment installer branded as **EVILSAAD**, built to run without root via `proot` on Termux/Android or standard Linux.

## Requirements

- `wget`
- `tar`
- `proot`
- `sha256sum` (optional, for checksum verification)

On Termux:

```bash
pkg update && pkg install wget tar proot coreutils
```

On Debian/Ubuntu:

```bash
sudo apt update && sudo apt install wget tar proot coreutils
```

## Install

```bash
git clone https://github.com/Coolboy-X/root-maker.git
cd root-maker
bash root-maker.sh
```

The script detects your architecture (`x86_64` → `amd64`, `aarch64` → `arm64`), fetches the latest `24.04.x` point release from Ubuntu's `SHA256SUMS`, verifies the download, extracts it into `./evilsaad-rootfs`, and generates `./start-evilsaad.sh`.

## Launch

```bash
./start-evilsaad.sh
```

Inside the environment:

```bash
apt update && apt upgrade -y
```

Type `exit` to leave.

Run a one-off command without entering a shell:

```bash
./start-evilsaad.sh "uname -a"
```

## Features

- Automatic point-release detection from official `SHA256SUMS`
- SHA-256 verification before extraction
- `proot --link2symlink` for rootless extraction on Termux/Android
- Prompts before removing an existing `evilsaad-rootfs/`
- Generated launcher with command passthrough

## Notes

- This is a PRoot container sharing the host kernel, not a full virtual machine.
- `ROOTFS_DIR` and `LAUNCHER` default to `$PWD`, so run the installer from the directory where you want the rootfs to live.
