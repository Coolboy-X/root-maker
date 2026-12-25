#!/usr/bin/env bash
# ==============================================================================
# EVILSAAD - Lightweight Ubuntu Environment Installer (PRoot)
# Supported Architectures: x86_64 (amd64), aarch64 (arm64)
# ==============================================================================

set -euo pipefail

# --- Configuration ---
BRAND_NAME="EVILSAAD"
UBUNTU_VERSION="24.04"
BASE_URL="https://cdimage.ubuntu.com/ubuntu-base/releases/${UBUNTU_VERSION}/release"
ROOTFS_DIR="${PWD}/evilsaad-rootfs"
LAUNCHER="${PWD}/start-evilsaad.sh"
WORKDIR="$(mktemp -d)"

# --- Colors ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
RESET='\033[0m'

cleanup() {
    rm -rf "${WORKDIR}"
}
trap cleanup EXIT

banner() {
    clear 2>/dev/null || true
    printf "%b" "${RED}${BOLD}"
    cat <<'EOF'
  ______ _    _ _____ _       _____         _    _____  
 |  ____| |  | |_   _| |     / ____|  /\   | |  |  __ \ 
 | |__  | |  | | | | | |    | (___   /  \  | |  | |  | |
 |  __| | |  | | | | | |     \___ \ / /\ \ | |  | |  | |
 | |____ \ \/ / _| |_| |____ ____) / ____ \| |__| |__| |
 |______| \__/ |_____|______|_____/_/    \_\____|_____/ 
EOF
    printf "%b\n" "${RESET}${CYAN}  Lightweight Ubuntu (${UBUNTU_VERSION} LTS) PRoot Installer${RESET}"
    printf "%b\n\n" "${CYAN}  ================================================${RESET}"
}

info()    { printf "%b\n" "${CYAN}[*]${RESET} $*"; }
success() { printf "%b\n" "${GREEN}[+]${RESET} $*"; }
warn()    { printf "%b\n" "${YELLOW}[!]${RESET} $*"; }
die()     { printf "%b\n" "${RED}[-] Error:${RESET} $*" >&2; exit 1; }

check_prerequisites() {
    info "Checking prerequisites..."

    local missing=()
    for cmd in wget tar proot; do
        if ! command -v "${cmd}" >/dev/null 2>&1; then
            missing+=("${cmd}")
        fi
    done

    if [[ ${#missing[@]} -gt 0 ]]; then
        warn "Missing required package(s): ${missing[*]}"
        if command -v pkg >/dev/null 2>&1; then
            info "Install them in Termux with: pkg update && pkg install -y ${missing[*]}"
        elif command -v apt-get >/dev/null 2>&1; then
            info "Install them with: sudo apt-get update && sudo apt-get install -y ${missing[*]}"
        fi
        die "Please install the missing prerequisite(s) and re-run this script."
    fi

    local machine_arch
    machine_arch="$(uname -m)"
    case "${machine_arch}" in
        x86_64)
            UBUNTU_ARCH="amd64"
            ;;
        aarch64)
            UBUNTU_ARCH="arm64"
            ;;
        *)
            die "Unsupported CPU architecture: ${machine_arch}. Only x86_64 (amd64) and aarch64 (arm64) are supported."
            ;;
    esac

    success "Detected architecture: ${machine_arch} (${UBUNTU_ARCH})"
}

confirm_overwrite() {
    if [[ -d "${ROOTFS_DIR}" ]]; then
        warn "Existing installation found at: ${ROOTFS_DIR}"
        read -r -p "Do you want to remove it and reinstall? [y/N]: " reply
        case "${reply}" in
            [yY]|[yY][eE][sS])
                info "Removing old rootfs..."
                chmod -R u+w "${ROOTFS_DIR}" 2>/dev/null || true
                rm -rf "${ROOTFS_DIR}"
                ;;
            *)
                die "Installation cancelled."
                ;;
        esac
    fi
}

resolve_rootfs_release() {
    info "Fetching latest Ubuntu ${UBUNTU_VERSION} Base release metadata..."
    ROOTFS_FILE=""
    ROOTFS_SHA256=""

    if wget -qO "${WORKDIR}/SHA256SUMS" "${BASE_URL}/SHA256SUMS"; then
        read -r ROOTFS_SHA256 ROOTFS_FILE < <(
            awk -v arch="${UBUNTU_ARCH}" '
                $2 ~ "^\\*?ubuntu-base-24\\.04(\\.[0-9]+)?-base-" arch "\\.tar\\.gz$" {
                    gsub(/^\*/, "", $2)
                    print $1, $2
                    exit
                }
            ' "${WORKDIR}/SHA256SUMS"
        ) || true
    fi

    # Fallback if metadata parsing fails
    if [[ -z "${ROOTFS_FILE}" ]]; then
        warn "Could not auto-detect point release from SHA256SUMS; using fallback filename."
        ROOTFS_FILE="ubuntu-base-${UBUNTU_VERSION}.5-base-${UBUNTU_ARCH}.tar.gz"
        ROOTFS_SHA256=""
    fi

    ROOTFS_URL="${BASE_URL}/${ROOTFS_FILE}"
    ARCHIVE_PATH="${WORKDIR}/${ROOTFS_FILE}"
    success "Target image: ${ROOTFS_FILE}"
}

download_and_verify() {
    info "Downloading Ubuntu rootfs from Official Ubuntu Servers..."
    if ! wget --show-progress -O "${ARCHIVE_PATH}" "${ROOTFS_URL}"; then
        die "Failed to download ${ROOTFS_URL}. Check your internet connection."
    fi

    if [[ -n "${ROOTFS_SHA256}" ]] && command -v sha256sum >/dev/null 2>&1; then
        info "Verifying SHA-256 checksum..."
        if ! printf "%s  %s\n" "${ROOTFS_SHA256}" "${ARCHIVE_PATH}" | sha256sum -c - >/dev/null 2>&1; then
            die "SHA-256 checksum verification failed! Aborting."
        fi
        success "Checksum verified."
    else
        warn "Skipping checksum verification."
    fi
}

extract_rootfs() {
    info "Extracting rootfs into ${ROOTFS_DIR}..."
    mkdir -p "${ROOTFS_DIR}"

    # Use proot --link2symlink to avoid hardlink/permission issues on non-root / Termux
    if ! proot --link2symlink tar -xzf "${ARCHIVE_PATH}" -C "${ROOTFS_DIR}" \
        --no-same-owner --exclude='dev/*' 2>/dev/null; then
        warn "Retrying extraction without proot wrapper..."
        tar -xzf "${ARCHIVE_PATH}" -C "${ROOTFS_DIR}" \
            --no-same-owner --exclude='dev/*'
    fi

    mkdir -p "${ROOTFS_DIR}"/{dev,proc,sys,tmp,root}
    chmod 1777 "${ROOTFS_DIR}/tmp"
    success "Rootfs extracted successfully."
}

configure_environment() {
    info "Configuring DNS, hostname, and ${BRAND_NAME} branding..."

    # Ensure apt/dpkg state directories exist and are writable under PRoot
    mkdir -p "${ROOTFS_DIR}"/var/lib/apt/lists/partial \
        "${ROOTFS_DIR}"/var/cache/apt/archives/partial \
        "${ROOTFS_DIR}"/var/lib/dpkg
    chmod 755 "${ROOTFS_DIR}/var/lib/apt/lists" "${ROOTFS_DIR}/var/lib/apt/lists/partial"
    printf 'APT::Sandbox::User "root";\n' > "${ROOTFS_DIR}/etc/apt/apt.conf.d/99proot-sandbox"

    # DNS configuration (remove symlink if present)
    rm -f "${ROOTFS_DIR}/etc/resolv.conf"
    cat > "${ROOTFS_DIR}/etc/resolv.conf" <<'EOF'
nameserver 1.1.1.1
nameserver 8.8.8.8
EOF

    # Hostname & hosts
    printf "%s\n" "${BRAND_NAME}" > "${ROOTFS_DIR}/etc/hostname"
    cat > "${ROOTFS_DIR}/etc/hosts" <<EOF
127.0.0.1   localhost ${BRAND_NAME}
::1         localhost ip6-localhost ip6-loopback
EOF

    # Login banner (MOTD)
    cat > "${ROOTFS_DIR}/etc/motd" <<EOF

================================================
   Welcome to ${BRAND_NAME} (Ubuntu ${UBUNTU_VERSION} LTS PRoot)
   Run 'apt update && apt upgrade -y' to start.
================================================

EOF

    # Custom shell prompt inside Ubuntu
    cat > "${ROOTFS_DIR}/root/.bashrc" <<'EOF'
# EVILSAAD Environment Prompt
export TERM="${TERM:-xterm-256color}"
export LANG="${LANG:-C.UTF-8}"
export LC_ALL="${LC_ALL:-C.UTF-8}"
PS1='\[\033[01;31m\]\u@EVILSAAD\[\033[00m\]:\[\033[01;34m\]\w\[\033[00m\]\$ '

alias ll='ls -alF --color=auto'
alias ls='ls --color=auto'
EOF

    success "Environment configured."
}

create_launcher() {
    info "Creating launcher script: ${LAUNCHER}"

    cat > "${LAUNCHER}" <<EOF
#!/usr/bin/env bash
set -euo pipefail

ROOTFS_DIR="${ROOTFS_DIR}"
export LD_PRELOAD=""

if [[ ! -d "\${ROOTFS_DIR}" ]]; then
    echo "Error: Rootfs directory not found at \${ROOTFS_DIR}" >&2
    exit 1
fi

if [[ \$# -eq 0 ]]; then
    exec proot \\
        --link2symlink \\
        -0 \\
        -r "\${ROOTFS_DIR}" \\
        -b /dev \\
        -b /proc \\
        -b /sys \\
        -w /root \\
        /usr/bin/env -i \\
            HOME=/root \\
            PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \\
            TERM="\${TERM:-xterm-256color}" \\
            LANG=C.UTF-8 \\
            /bin/bash --login
else
    exec proot \\
        --link2symlink \\
        -0 \\
        -r "\${ROOTFS_DIR}" \\
        -b /dev \\
        -b /proc \\
        -b /sys \\
        -w /root \\
        /usr/bin/env -i \\
            HOME=/root \\
            PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \\
            TERM="\${TERM:-xterm-256color}" \\
            LANG=C.UTF-8 \\
            /bin/bash -c "\$*"
fi
EOF

    chmod +x "${LAUNCHER}"
    success "Launcher created."
}

main() {
    banner
    check_prerequisites
    confirm_overwrite
    resolve_rootfs_release
    download_and_verify
    extract_rootfs
    configure_environment
    create_launcher

    printf "\n%b\n" "${GREEN}${BOLD}[+] ${BRAND_NAME} Ubuntu installation complete!${RESET}"
    printf "%b\n" "    Start the environment with: ${BOLD}./start-evilsaad.sh${RESET}"
    printf "%b\n" "    Inside Ubuntu, run:         ${BOLD}apt update && apt upgrade -y${RESET}"
    printf "%b\n\n" "    To exit Ubuntu, type:       ${BOLD}exit${RESET}"
}

main "$@"