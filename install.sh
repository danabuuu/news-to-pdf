#!/bin/bash
# install.sh
# Sets up the Apple News → PDF keyboard shortcut on macOS.
#
# What this script does:
#   1. Installs Homebrew (if missing)
#   2. Installs skhd (hotkey daemon) via Homebrew
#   3. Copies the capture scripts to ~/.local/bin/
#   4. Merges the hotkey config into ~/.config/skhd/skhdrc
#   5. Creates the output folder
#   6. Opens System Settings for the required permissions
#   7. Starts skhd (after permissions are granted) and verifies it is running
#
# Local install (after git clone):
#   chmod +x install.sh && ./install.sh
#
# One-liner remote install:
#   curl -fsSL https://raw.githubusercontent.com/YOUR_USERNAME/news-to-pdf/main/install.sh | bash

set -euo pipefail

# ── Must NOT run as root / sudo ───────────────────────────────────────────────
if [[ "$EUID" -eq 0 ]]; then
    echo "[ERROR] Do not run this script with sudo." >&2
    echo "        Run it as your normal user:  ./install.sh" >&2
    exit 1
fi

# ── GitHub source (update YOUR_USERNAME after you publish the repo) ────────────
GITHUB_USER="danabuuu"
REPO_RAW="https://raw.githubusercontent.com/${GITHUB_USER}/news-to-pdf/main"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo "")"
BIN_DIR="$HOME/.local/bin"
SKHD_CFG="$HOME/.config/skhd/skhdrc"
HOTKEY_MARKER="# Apple News → PDF"

GREEN="\033[0;32m"
YELLOW="\033[1;33m"
RED="\033[0;31m"
RESET="\033[0m"

info()    { echo -e "${GREEN}[INFO]${RESET}  $*"; }
warn()    { echo -e "${YELLOW}[WARN]${RESET}  $*"; }
success() { echo -e "${GREEN}[DONE]${RESET}  $*"; }
die()     { echo -e "${RED}[ERROR]${RESET} $*" >&2; exit 1; }

# ── Helper: copy from local clone OR download from GitHub ─────────────────────
fetch_file() {
    local filename="$1"
    local dest="$2"
    local local_src="$SCRIPT_DIR/$filename"

    if [[ -f "$local_src" ]]; then
        cp "$local_src" "$dest"
    else
        if [[ "$GITHUB_USER" == "YOUR_USERNAME" ]]; then
            die "Remote install requires GITHUB_USER to be set in this script."
        fi
        info "Downloading ${filename}…"
        curl -fsSL "${REPO_RAW}/${filename}" -o "$dest"
    fi
}

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Apple News → PDF  ·  Installer"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# ── 1. Homebrew ────────────────────────────────────────────────────────────────
# Load brew onto PATH now in case it was installed in a previous run but the
# shell session never sourced the new PATH (handles both Apple Silicon & Intel).
_load_brew_shellenv() {
    if   [[ -x /opt/homebrew/bin/brew ]]; then eval "$(/opt/homebrew/bin/brew shellenv)"   # Apple Silicon
    elif [[ -x /usr/local/bin/brew    ]]; then eval "$(/usr/local/bin/brew shellenv)"       # Intel
    fi
}
_load_brew_shellenv

if ! command -v brew &>/dev/null; then
    info "Homebrew not found — installing…"
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    # Re-load PATH immediately so the rest of this script can call 'brew'
    _load_brew_shellenv
    command -v brew &>/dev/null || die "Homebrew install finished but 'brew' is still not on PATH. Open a new terminal and re-run install.sh"
else
    info "Homebrew already installed."
fi

# ── 2. Install skhd ───────────────────────────────────────────────────────────
if ! brew list skhd &>/dev/null; then
    info "Installing skhd…"
    brew tap koekeishiya/formulae
    brew install koekeishiya/formulae/skhd
else
    info "skhd already installed."
fi

# Resolve Homebrew's bin/skhd symlink to the real binary path. macOS TCC keys
# permissions to this resolved path, not to /opt/homebrew/bin/skhd.
resolve_real_path() {
    local path="$1"
    while [[ -L "$path" ]]; do
        local dir
        dir="$(cd -P "$(dirname "$path")" && pwd)"
        path="$(readlink "$path")"
        [[ "$path" = /* ]] || path="$dir/$path"
    done
    printf '%s\n' "$(cd -P "$(dirname "$path")" && pwd)/$(basename "$path")"
}
SKHD_BIN="$(command -v skhd)" || die "skhd is installed but was not found on PATH."
SKHD_REAL="$(resolve_real_path "$SKHD_BIN")"

_MACOS_VERSION="$(sw_vers -productVersion)"
_MACOS_MAJOR="${_MACOS_VERSION%%.*}"
_MACOS_REST="${_MACOS_VERSION#*.}"
_MACOS_MINOR="${_MACOS_REST%%.*}"
_MACOS_MINOR="${_MACOS_MINOR:-0}"
IS_MACOS_27_3_PLUS=0
if [[ "$_MACOS_MAJOR" -gt 27 ]] || [[ "$_MACOS_MAJOR" -eq 27 && "$_MACOS_MINOR" -ge 3 ]]; then
    IS_MACOS_27_3_PLUS=1
fi

# ── 3. Copy scripts to ~/.local/bin/ ──────────────────────────────────────────
info "Installing capture scripts to ${BIN_DIR}…"
mkdir -p "$BIN_DIR"

fetch_file "news_to_pdf.sh"  "$BIN_DIR/news_to_pdf.sh"
fetch_file "combine_pdf.py"  "$BIN_DIR/combine_pdf.py"
fetch_file "strip_nav.swift" "$BIN_DIR/strip_nav.swift"
chmod +x "$BIN_DIR/news_to_pdf.sh"
chmod +x "$BIN_DIR/combine_pdf.py"

# ── Compile the nav-stripping Swift helper (requires Xcode Command Line Tools) ─
SWIFT_BIN="$BIN_DIR/strip_nav"
SWIFT_SRC="$BIN_DIR/strip_nav.swift"
if command -v xcrun &>/dev/null && xcrun --find swiftc &>/dev/null 2>&1; then
    info "Compiling nav-strip helper (strip_nav)…"
    BUILD_TMP="$(mktemp /tmp/strip_nav_XXXXXX.swift)"
    cp "$SWIFT_SRC" "$BUILD_TMP"
    if xcrun swiftc -O "$BUILD_TMP" -o "$SWIFT_BIN" \
            -framework Foundation -framework CoreGraphics -framework ImageIO 2>&1; then
        rm -f "$BUILD_TMP"
        success "strip_nav compiled → ${SWIFT_BIN}"
    else
        rm -f "$BUILD_TMP"
        warn "Swift compilation failed — nav stripping will be skipped at runtime."
    fi
else
    warn "swiftc not found — nav stripping will be skipped. Install Xcode Command Line Tools then re-run install.sh."
fi

success "Scripts installed."

# ── 4. Merge hotkey config into ~/.config/skhd/skhdrc ─────────────────────────
info "Configuring skhd hotkey…"

# If ~/.config exists but is owned by root, reclaim it
if [[ -e "$HOME/.config" ]]; then
    config_owner=$(stat -f "%Su" "$HOME/.config" 2>/dev/null || stat -c "%U" "$HOME/.config" 2>/dev/null)
    if [[ "$config_owner" != "$(whoami)" ]]; then
        warn "~/.config is owned by '$config_owner' — reclaiming with sudo chown…"
        sudo chown -R "$(whoami)" "$HOME/.config" || die "Could not chown ~/.config. Try: sudo chown -R \$(whoami) ~/.config"
    fi
fi
mkdir -p "$HOME/.config/skhd"
chmod u+rwx "$HOME/.config" "$HOME/.config/skhd"
touch "$SKHD_CFG"

if grep -qF "$HOTKEY_MARKER" "$SKHD_CFG"; then
    warn "Hotkey already present in $SKHD_CFG — skipping."
else
    echo "" >> "$SKHD_CFG"
    SKHD_SNIPPET="$(mktemp /tmp/news_pdf_skhdrc_XXXXXX)"
    fetch_file "skhdrc" "$SKHD_SNIPPET"
    cat "$SKHD_SNIPPET" >> "$SKHD_CFG"
    rm -f "$SKHD_SNIPPET"
    success "Hotkey added to $SKHD_CFG"
fi

# ── 5. Create output directory ────────────────────────────────────────────────
mkdir -p "$HOME/Documents/News PDFs"
success "Output folder ready: ~/Documents/News PDFs/"

# ── 6. Permission prompts ──────────────────────────────────────────────────────
# Build the correct System Settings URLs for the running macOS version.
# macOS 13 (Ventura) introduced the new Settings app with different URL routes.
if [[ "$_MACOS_MAJOR" -ge 13 ]]; then
    _URL_ACCESSIBILITY="x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
    _URL_SCREEN_REC="x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture"
else
    _URL_ACCESSIBILITY="x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    _URL_SCREEN_REC="x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
fi

SCREEN_PANE_NAME="Screen & System Audio Recording"
if [[ "$_MACOS_MAJOR" -lt 15 ]]; then
    SCREEN_PANE_NAME="Screen Recording"
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo -e "${YELLOW}  ACTION REQUIRED: Two Permissions Needed${RESET}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "  skhd binary: ${SKHD_REAL}"
echo ""

if [[ "$IS_MACOS_27_3_PLUS" -eq 1 ]]; then
    echo "  macOS ${_MACOS_VERSION} splits the old Accessibility permission in two."
    echo "  The Privacy & Security → Accessibility pane is now only for Apple-"
    echo "  designated assistive apps and has no [+] button — do not use it for skhd."
    echo ""
    echo "  skhd must be granted whole-Mac control under:"
    echo "    Privacy & Security → System & App Protection Override"
    echo ""
    echo "  1) Open System & App Protection Override, click [+] and choose:"
    echo "       ${SKHD_REAL}"
    echo "     (press Cmd+Shift+G in the picker and paste that path)"
    echo "  2) On 'Choose Apps for skhd to Control', click 'Override System Protections'"
    echo "     (bottom left), NOT the blue 'Choose Apps' button. Single-app access"
    echo "     lets skhd start but it will not receive global key presses."
    echo "  3) Confirm the prompts, click 'Allow System & App Protection Override',"
    echo "     and authenticate. A red warning badge on the entry is expected."
    echo "  4) If skhd was already added for single apps, remove it with [-] and re-add."
    echo ""
    read -rp "  Press Enter to open System & App Protection Override…" </dev/tty
    open "$_URL_ACCESSIBILITY"

    echo ""
    echo "  After adding skhd there, come back here."
    read -rp "  Press Enter to open ${SCREEN_PANE_NAME}…" </dev/tty
    open "$_URL_SCREEN_REC"

    echo ""
    warn "Screen capture cannot be granted automatically by a script on macOS."
    echo "  In ${SCREEN_PANE_NAME}, click [+] and add the same skhd binary:"
    echo "    ${SKHD_REAL}"
    echo "  If System Settings did not open to that pane directly, navigate to:"
    echo "  System Settings → Privacy & Security → ${SCREEN_PANE_NAME}"
elif [[ "$_MACOS_MAJOR" -eq 27 ]]; then
    echo "  On macOS 27.0–27.2 the control permission is called"
    echo "  'Device Control & Data Access'."
    echo ""
    echo "  1) Control permission — click [+], choose skhd and enable it:"
    echo "       ${SKHD_REAL}"
    echo "     (press Cmd+Shift+G in the picker and paste that path)"
    echo "  2) ${SCREEN_PANE_NAME} — click [+], choose the same skhd binary, and enable it."
    echo ""
    read -rp "  Press Enter to open Device Control & Data Access…" </dev/tty
    open "$_URL_ACCESSIBILITY"

    echo ""
    echo "  After adding skhd there, come back here."
    read -rp "  Press Enter to open ${SCREEN_PANE_NAME}…" </dev/tty
    open "$_URL_SCREEN_REC"

    echo ""
    warn "Screen capture cannot be granted automatically by a script on macOS."
    echo "  In ${SCREEN_PANE_NAME}, click [+] and add the same skhd binary:"
    echo "    ${SKHD_REAL}"
elif [[ "$_MACOS_MAJOR" -eq 26 ]]; then
    echo "  1) Accessibility — click [+], choose skhd and enable it:"
    echo "       ${SKHD_REAL}"
    echo "     (press Cmd+Shift+G in the picker and paste that path)"
    echo "     On macOS 26.1+, System Settings may hide the added CLI entry."
    echo "     If [+] does not stick, drag the binary from Finder into the list."
    echo "  2) ${SCREEN_PANE_NAME} — click [+], choose the same skhd binary, and enable it."
    echo ""
    read -rp "  Press Enter to open Accessibility settings…" </dev/tty
    open "$_URL_ACCESSIBILITY"

    echo ""
    echo "  After adding skhd there, come back here."
    read -rp "  Press Enter to open ${SCREEN_PANE_NAME}…" </dev/tty
    open "$_URL_SCREEN_REC"

    echo ""
    warn "Screen capture cannot be granted automatically by a script on macOS."
    echo "  If System Settings did not open directly, navigate to:"
    echo "  System Settings → Privacy & Security → ${SCREEN_PANE_NAME}"
    echo "  then click [+] and add: ${SKHD_REAL}"
else
    echo "  1) Accessibility — click [+], choose skhd and enable it:"
    echo "       ${SKHD_REAL}"
    echo "  2) ${SCREEN_PANE_NAME} — click [+], choose the same skhd binary, and enable it."
    echo ""
    read -rp "  Press Enter to open Accessibility settings…" </dev/tty
    open "$_URL_ACCESSIBILITY"

    echo ""
    echo "  After adding skhd there, come back here."
    read -rp "  Press Enter to open ${SCREEN_PANE_NAME}…" </dev/tty
    open "$_URL_SCREEN_REC"

    echo ""
    warn "Screen capture cannot be granted automatically by a script on macOS."
    echo "  If System Settings did not open directly, navigate to:"
    echo "  System Settings → Privacy & Security → ${SCREEN_PANE_NAME}"
    echo "  then click [+] and add: ${SKHD_REAL}"
fi

# ── 7. Start/restart skhd after permissions are granted ───────────────────────
# skhd must be started AFTER permissions exist. If it starts without them, it
# exits with status 0 and launchd's KeepAlive does not restart it. Existing
# installs need a restart to pick up newly granted permissions too.
info "Starting skhd with the new permissions…"
if grep -qE 'com\.(koekeishiya|asmvik)\.skhd' <<< "$(launchctl list 2>/dev/null || true)"; then
    skhd --restart-service || warn "Could not restart skhd service."
else
    skhd --start-service || warn "Could not start skhd service."
fi
sleep 1
if pgrep -x skhd >/dev/null 2>&1; then
    success "skhd is running and will start at every login."
else
    warn "skhd is not running. Last lines of /tmp/skhd_${USER}.err.log:"
    tail -n 5 "/tmp/skhd_${USER}.err.log" 2>/dev/null || true
    if [[ "$IS_MACOS_27_3_PLUS" -eq 1 ]]; then
        warn "On macOS 27.3+, make sure skhd has whole-Mac control under System & App Protection Override ('Override System Protections')."
    else
        warn "Make sure skhd is enabled under Accessibility, then run: skhd --restart-service"
    fi
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo -e "${GREEN}  Installation complete!${RESET}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "  HOW TO USE"
echo "  ──────────"
echo "  1. Open Apple News and navigate to an article."
echo "  2. Press  Cmd + Shift + P"
echo "  3. The screen will scroll automatically from top to"
echo "     bottom, taking screenshots as it goes."
echo "  4. A notification will appear when the PDF is ready."
echo "  5. The PDF opens automatically in Preview."
echo ""
echo "  WHERE ARE MY PDFS?"
echo "  ───────────────────"
echo "  ~/Documents/News PDFs/"
echo "  Files are named:  news_article_YYYYMMDD_HHMMSS.pdf"
echo ""
echo "  TIPS"
echo "  ────"
echo "  • The hotkey only fires inside Apple News — it won't"
echo "    interfere with Cmd+Shift+P in other apps."
echo "  • Very long articles are capped at 60 pages."
echo "  • If capture looks cut off, make sure the News window"
echo "    is fully visible (not partially behind another window)."
echo ""
echo "  TROUBLESHOOTING"
echo "  ───────────────"
echo "  • Nothing happens?  Check skhd is running with: pgrep -x skhd"
echo "    On macOS 27.3+, skhd must be allowed under System & App Protection"
echo "    Override with 'Override System Protections' (whole-Mac control),"
echo "    then run: skhd --restart-service"
echo "  • PDF creation failed?  Check /tmp/news_pdf.log"
echo "  • Hotkey stopped working after reboot or brew upgrade?"
echo "    Run:  skhd --restart-service  (re-grant permissions after brew upgrade)"
echo ""
echo "  MORE INFO"
echo "  ─────────"
echo "  https://github.com/danabuuu/news-to-pdf"
echo ""
