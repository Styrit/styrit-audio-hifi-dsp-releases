#!/usr/bin/env bash
#
# Install, update or remove Styrit Audio HiFi DSP on Ubuntu (.deb package).
#
#   curl -fsSL https://raw.githubusercontent.com/Styrit/styrit-audio-hifi-dsp-releases/main/styrit-audio.sh | bash
#
# Run with --help for all commands and options.

set -euo pipefail

APP="Styrit Audio HiFi DSP"
REPO="Styrit/styrit-audio-hifi-dsp-releases"
PACKAGE="styrit-audio-hi-fi-dsp"
APP_ID="com.styrit.hifidsp"
BINARY="hifi-dsp"
# The app resolves its files the same way; it ignores relative XDG paths.
CONFIG_DIR="${XDG_CONFIG_HOME:-}"
[[ $CONFIG_DIR == /* ]] || CONFIG_DIR="$HOME/.config"
DATA_DIR="${XDG_DATA_HOME:-}"
[[ $DATA_DIR == /* ]] || DATA_DIR="$HOME/.local/share"
CACHE_DIR="${XDG_CACHE_HOME:-}"
[[ $CACHE_DIR == /* ]] || CACHE_DIR="$HOME/.cache"
SINK_FILE="$CONFIG_DIR/pipewire/pipewire.conf.d/60-styrit-virtual-audio.conf"
LOCK_DIR="$CONFIG_DIR/wireplumber/wireplumber.conf.d"
AUTOSTART_FILE="$HOME/.config/autostart/$APP.desktop"

ASSUME_YES=0
PURGE=0
PRERELEASE=0
FORCE=0
DEB_FILE=""
TMP_DIR=""

# --- output helpers --------------------------------------------------------

if [[ -t 2 ]]; then
    BOLD=$'\e[1m' RED=$'\e[31m' GREEN=$'\e[32m' YELLOW=$'\e[33m' RESET=$'\e[0m'
else
    BOLD="" RED="" GREEN="" YELLOW="" RESET=""
fi

info() { printf '%s\n' "$*" >&2; }
step() { printf '%s==>%s %s\n' "$BOLD" "$RESET" "$*" >&2; }
ok()   { printf '%s%s%s\n' "$GREEN" "$*" "$RESET" >&2; }
warn() { printf '%sWarning:%s %s\n' "$YELLOW" "$RESET" "$*" >&2; }
die()  { printf '%sError:%s %s\n' "$RED" "$RESET" "$*" >&2; exit 1; }

usage() {
    cat <<USAGE
Installs $APP for Ubuntu 24.04 or newer (x64).

Usage: styrit-audio.sh [COMMAND] [OPTIONS]

Commands:
  (none)        Install if the app is missing, otherwise ask what to do
  install       Install or reinstall the latest release
  update        Install the latest release if it is newer
  uninstall     Remove the app, unlock its DACs and remove its virtual output
  status        Show the installed version and locked DACs

Options:
  --prerelease  Also consider pre-releases (used anyway while no stable release exists)
  --file PATH   Install a local .deb instead of downloading
  --purge       With uninstall: also delete settings, presets and measurements
  --force       With update: reinstall even if already up to date
  -y, --yes     Do not ask, assume "yes"; never deletes data without --purge
  -h, --help    Show this help

Environment:
  STYRIT_VERSION  Version to install, such as 0.1.4 (default: latest)
USAGE
}

# Prompts read from /dev/tty, so they also work with "curl ... | bash".
have_tty() { { : </dev/tty; } 2>/dev/null; }

confirm() { # confirm "Question?" [default y|n]
    local default="${2:-y}" reply hint="[Y/n]"
    [[ $default == n ]] && hint="[y/N]"
    if ((ASSUME_YES)); then return 0; fi
    have_tty || die "No terminal to ask \"$1\" Run again with --yes."
    read -r -p "$1 $hint " reply </dev/tty || reply=""
    reply="${reply:-$default}"
    [[ $reply =~ ^[YyJj] ]]
}

cleanup() { [[ -z $TMP_DIR ]] || rm -rf -- "$TMP_DIR"; }

need() { command -v "$1" >/dev/null 2>&1 || die "'$1' is required but not installed."; }

# --- state -----------------------------------------------------------------

installed_version() { # empty if not installed
    local state
    state="$(dpkg-query -W -f='${db:Status-Status} ${Version}' "$PACKAGE" 2>/dev/null)" || return 0
    [[ $state != "installed "* ]] || printf '%s' "${state#installed }"
}

app_running() { pgrep -u "$(id -u)" -x "$BINARY" >/dev/null 2>&1; }

lock_files() { compgen -G "$LOCK_DIR/60-styrit-dac-lock-*.conf" || true; }

# --- download --------------------------------------------------------------

# Prints "version prerelease(0|1) sha256 url" of the release to install.
find_release() {
    local json
    need curl
    need python3
    json="$(curl -fsSL -H 'Accept: application/vnd.github+json' \
        "https://api.github.com/repos/$REPO/releases?per_page=100")" ||
        die "Could not read the release list from GitHub."
    # -I: ignore Python files in the current directory.
    python3 -I -c '
import json, re, sys
wanted, prereleases = sys.argv[1].removeprefix("v"), sys.argv[2] == "1"
found = []
for release in json.load(sys.stdin):
    match = re.fullmatch(r"v(\d+)\.(\d+)\.(\d+)", release["tag_name"])
    if not match or release["draft"]:
        continue
    version = release["tag_name"][1:]
    for asset in release["assets"]:
        digest = re.fullmatch(r"sha256:([0-9a-f]{64})", asset.get("digest") or "")
        if asset["name"] == f"Styrit-Audio-HiFi-DSP_{version}_amd64.deb" and digest:
            found.append((tuple(map(int, match.groups())), version, release["prerelease"],
                          digest[1], asset["browser_download_url"]))
if wanted:
    found = [entry for entry in found if entry[1] == wanted]
elif not prereleases:
    found = [entry for entry in found if not entry[2]] or found
if found:
    _, version, prerelease, digest, url = max(found)
    print(version, int(prerelease), digest, url)
' "${STYRIT_VERSION:-}" "$PRERELEASE" <<<"$json" || die "Could not evaluate the release list."
}

download() { # download <sha256> <url>, prints the file
    local file="$TMP_DIR/${2##*/}"
    step "Downloading ${2##*/}"
    curl -fL --progress-bar -o "$file" "$2" || die "Download failed."
    step "Verifying checksum"
    sha256sum --quiet -c - <<<"$1  $file" >&2 || die "Checksum mismatch, the download is corrupted."
    printf '%s' "$file"
}

# --- install / update ------------------------------------------------------

install_deb() { # install_deb <file> [expected version]
    local version current options=()
    [[ $(dpkg-deb -f "$1" Package 2>/dev/null) == "$PACKAGE" ]] || die "$1 is not a $APP package."
    version="$(dpkg-deb -f "$1" Version)"
    [[ -z ${2:-} || $version == "$2" ]] || die "The package contains version $version instead of $2."

    current="$(installed_version)"
    if [[ $current == "$version" ]]; then
        options+=(--reinstall)
    elif [[ -n $current ]] && dpkg --compare-versions "$version" lt "$current"; then
        warn "$version is older than the installed $current and may not read its settings and presets."
        confirm "Downgrade anyway?" n || { info "Nothing changed."; return; }
        options+=(--allow-downgrades)
    fi

    step "Installing $APP $version (needs administrator rights)"
    sudo apt-get install -y "${options[@]}" "$1" </dev/null || die "Installation failed."
    # The package ships the virtual output; a second file would create it twice.
    rm -f -- "$SINK_FILE"

    ok "$APP $version is installed."
    if app_running; then
        info "Restart the app to use the new version."
    else
        info "Start it from your app menu."
    fi
}

do_install() { # do_install [only if newer: 0|1]
    local only_newer="${1:-0}" release version prerelease digest url current file
    [[ $(dpkg --print-architecture) == amd64 ]] || die "Only x64 (amd64) computers are supported."
    need sudo
    need apt-get

    TMP_DIR="$(mktemp -d)"
    trap cleanup EXIT
    # apt reads the package as its own user.
    chmod 755 "$TMP_DIR"

    if [[ -n $DEB_FILE ]]; then
        cp -- "$DEB_FILE" "$TMP_DIR/package.deb"
        chmod 644 "$TMP_DIR/package.deb"
        install_deb "$TMP_DIR/package.deb"
        return
    fi

    release="$(find_release)"
    [[ -n $release ]] || die "No Linux release found${STYRIT_VERSION:+ for version $STYRIT_VERSION}."
    read -r version prerelease digest url <<<"$release"
    current="$(installed_version)"
    if ((only_newer && !FORCE)) && [[ -n $current ]] &&
        dpkg --compare-versions "$version" le "$current"; then
        ok "$APP $current is up to date."
        return
    fi
    ((!prerelease)) || warn "$version is a pre-release."
    file="$(download "$digest" "$url")"
    chmod 644 "$file"
    install_deb "$file" "$version"
}

# --- uninstall -------------------------------------------------------------

do_uninstall() {
    local current locks restart=() file
    current="$(installed_version)"
    # A lock outlives the package: without this the DAC stays hidden from the desktop.
    locks="$(lock_files)"
    if [[ -z $current && -z $locks && ! -e $SINK_FILE ]] && ((!PURGE)); then
        info "$APP is not installed."
        return
    fi
    ! app_running || die "$APP is running. Close it first."
    confirm "Remove $APP${current:+ $current}?" || { info "Nothing changed."; return; }
    if ((!PURGE && !ASSUME_YES)) && [[ -d $DATA_DIR/$APP_ID ]]; then
        if confirm "Also delete all settings, presets and measurements?" n; then PURGE=1; fi
    fi

    if [[ -n $current ]]; then
        step "Removing the package (needs administrator rights)"
        sudo apt-get remove -y "$PACKAGE" </dev/null || die "Removal failed."
        restart=(pipewire.service wireplumber.service pipewire-pulse.service)
    fi
    if [[ -e $SINK_FILE ]]; then
        rm -f -- "$SINK_FILE"
        restart=(pipewire.service wireplumber.service pipewire-pulse.service)
    fi
    if [[ -n $locks ]]; then
        step "Unlocking DACs"
        while IFS= read -r file; do rm -f -- "$file"; done <<<"$locks"
        ((${#restart[@]})) || restart=(wireplumber.service)
    fi
    if grep -qsF "/usr/bin/$BINARY" "$AUTOSTART_FILE"; then rm -f -- "$AUTOSTART_FILE"; fi

    if ((PURGE)); then
        step "Deleting settings, presets and measurements"
        rm -rf -- "${DATA_DIR:?}/$APP_ID" "${CONFIG_DIR:?}/$APP_ID" "${CACHE_DIR:?}/$APP_ID"
    elif [[ -d $DATA_DIR/$APP_ID ]]; then
        info "Settings, presets and measurements remain in $DATA_DIR/$APP_ID."
    fi

    if ((${#restart[@]})); then
        if confirm "Restart the sound system now? Playback stops briefly."; then
            systemctl --user restart "${restart[@]}" ||
                warn "The sound system could not be restarted. Log out and in again."
        else
            info "Log out and in again to remove the virtual output and unlock DACs."
        fi
    fi
    ok "$APP has been removed."
}

do_status() {
    local current file
    current="$(installed_version)"
    if [[ -n $current ]]; then
        info "$APP $current is installed."
    else
        info "$APP is not installed."
    fi
    while IFS= read -r file; do
        [[ -n $file ]] || continue
        file="${file##*/60-styrit-dac-lock-}"
        info "Locked DAC: ${file%.conf}"
    done <<<"$(lock_files)"
}

do_interactive() {
    local current choice
    current="$(installed_version)"
    if [[ -z $current ]]; then
        if confirm "Install $APP?"; then do_install; fi
        return
    fi
    if ((ASSUME_YES)) || ! have_tty; then
        do_install 1
        return
    fi
    info "$APP $current is installed."
    info "  1) Update"
    info "  2) Reinstall"
    info "  3) Uninstall"
    info "  4) Cancel"
    read -r -p "Choose [1-4]: " choice </dev/tty || choice=4
    case "$choice" in
        1) do_install 1 ;;
        2) do_install ;;
        3) do_uninstall ;;
        *) info "Nothing changed." ;;
    esac
}

main() {
    local command=""
    while (($#)); do
        case "$1" in
            install | update | uninstall | status) command="$1" ;;
            remove) command="uninstall" ;;
            --file) DEB_FILE="${2:?--file needs a path}"; shift ;;
            --file=*) DEB_FILE="${1#--file=}" ;;
            --prerelease) PRERELEASE=1 ;;
            --purge) PURGE=1 ;;
            --force) FORCE=1 ;;
            -y | --yes) ASSUME_YES=1 ;;
            -h | --help) usage; return ;;
            *) usage >&2; die "Unknown argument: $1" ;;
        esac
        shift
    done
    [[ $EUID -ne 0 ]] || die "Run this script as your normal user, not as root."
    command -v dpkg-query >/dev/null 2>&1 || die "This script needs Ubuntu or another Debian-based system."
    [[ -z $DEB_FILE || -f $DEB_FILE ]] || die "File not found: $DEB_FILE"

    case "$command" in
        install) do_install ;;
        update) do_install 1 ;;
        uninstall) do_uninstall ;;
        status) do_status ;;
        "") do_interactive ;;
    esac
}

# Everything runs from here, so a partially downloaded script does nothing.
main "$@"
