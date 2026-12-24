#!/usr/bin/env bash
set -euo pipefail

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CFG_DIR="$BASE_DIR/config"
PATCH_DIR="$BASE_DIR/patches"
BACKUP_DIR="$BASE_DIR/backups"

# Pinned upstream commits verified against patches/*.patch
OPEN_FPRINTD_SHA="b7073730bccca36e84484e3fcb4f8253ea038d07"
PYTHON_VALIDITY_SHA="a6bbc21dce7b8b3c3cd92378a0b2579a2fb45920"

# Official Lenovo driver package containing 6_07f_lenovo_mis_qm.xpfwext
LENOVO_FW_URL="https://download.lenovo.com/pccbbs/mobiles/nz3gf07w.exe"
LENOVO_FW_SHA512="a4a4e6058b1ea8ab721953d2cfd775a1e7bc589863d160e5ebbb90344858f147d695103677a8df0b2de0c95345df108bda97196245b067f45630038fb7c807cd"
LENOVO_FW_BLOB="6_07f_lenovo_mis_qm.xpfwext"

ENABLE_LOGIN=1
MAX_TRIES=3

usage() {
    cat <<EOF
Usage: sudo ./install.sh [OPTIONS]

OEM-native Synaptics 06cb:009a fingerprint reader setup for Linux Mint 22.x (Fingwit).
Preserves native fprintd, libpam-fprintd, libpam-fingwit, and fingwit packages.

Options:
  --no-login       Keep LightDM initial login password-only (avoids locked GNOME Keyring
                   on boot; still enables fingerprint for lock screen, sudo, and polkit)
  --max-tries=N    Set pam_fprintd.so max-tries before password fallback (default: 3)
  -h, --help       Show this help message
EOF
}

for arg in "$@"; do
    case "$arg" in
        --no-login)
            ENABLE_LOGIN=0
            ;;
        --max-tries=*)
            MAX_TRIES="${arg#*=}"
            if ! [[ "$MAX_TRIES" =~ ^[1-9][0-9]*$ ]]; then
                echo "ERROR: --max-tries must be a positive integer (got '$MAX_TRIES')." >&2
                exit 1
            fi
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "ERROR: Unknown option: $arg" >&2
            usage >&2
            exit 1
            ;;
    esac
done

if [ "$(id -u)" -ne 0 ]; then
    echo "ERROR: Please run this script with sudo (e.g. sudo ./install.sh)." >&2
    exit 1
fi

TARGET_USER="${SUDO_USER:-$(id -un)}"

echo "==> [1/8] Checking hardware and backing up existing PAM/D-Bus configs..."
if command -v lsusb >/dev/null 2>&1; then
    if lsusb -d 06cb:009a >/dev/null 2>&1; then
        echo "  Detected: $(lsusb -d 06cb:009a)"
    else
        echo "  WARNING: USB device 06cb:009a not currently detected by lsusb."
        echo "           Continuing setup anyway; check BIOS/hardware if it stays missing."
    fi
fi

mkdir -p "$BACKUP_DIR"
for f in \
    /etc/pam.d/common-auth \
    /etc/pam.d/lightdm \
    /etc/pam.d/cinnamon-screensaver \
    /etc/pam.d/sudo \
    /usr/share/dbus-1/system-services/net.reactivated.Fprint.service \
    /usr/share/pam-configs/fingwit; do
    if [ -f "$f" ]; then
        cp -n "$f" "$BACKUP_DIR/$(basename "$f").orig" 2>/dev/null || true
    fi
done
dpkg -l fprintd libpam-fprintd libpam-fingwit fingwit > "$BACKUP_DIR/pkg-status.txt" 2>/dev/null || true

echo "==> [2/8] Installing prerequisites via apt (preserving all Mint fingerprint packages)..."
apt-get update
apt-get install -y curl patch innoextract python3-usb python3-setuptools python3-pip usbutils

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> [3/8] Fetching and patching pinned upstream sources..."
mkdir -p "$TMP_DIR/open-fprintd" "$TMP_DIR/python-validity"

curl -fsSL "https://github.com/uunicorn/open-fprintd/archive/${OPEN_FPRINTD_SHA}.tar.gz" \
    | tar -xz --strip-components=1 -C "$TMP_DIR/open-fprintd"
patch -p1 --fuzz=0 --batch -d "$TMP_DIR/open-fprintd" < "$PATCH_DIR/open-fprintd-fingwit.patch"

curl -fsSL "https://github.com/uunicorn/python-validity/archive/${PYTHON_VALIDITY_SHA}.tar.gz" \
    | tar -xz --strip-components=1 -C "$TMP_DIR/python-validity"
patch -p1 --fuzz=0 --batch -d "$TMP_DIR/python-validity" < "$PATCH_DIR/python-validity-06cb-009a.patch"

echo "==> [4/8] Installing patched openfprintd and validitysensor Python packages..."
pip3 install --break-system-packages --no-build-isolation --no-deps --force-reinstall "$TMP_DIR/open-fprintd"
pip3 install --break-system-packages --no-build-isolation --no-deps --force-reinstall "$TMP_DIR/python-validity"

echo "==> [5/8] Installing daemon executables, D-Bus policy, config, and playground scripts..."
install -d -m 0755 /usr/local/lib/open-fprintd
install -m 0755 "$TMP_DIR/open-fprintd/dbus_service/open-fprintd" /usr/local/lib/open-fprintd/open-fprintd
install -m 0755 "$TMP_DIR/open-fprintd/scripts/suspend.py" /usr/local/lib/open-fprintd/suspend.py
install -m 0755 "$TMP_DIR/open-fprintd/scripts/resume.py" /usr/local/lib/open-fprintd/resume.py

install -d -m 0755 /usr/local/lib/python-validity
install -m 0755 "$TMP_DIR/python-validity/dbus_service/dbus-service" /usr/local/lib/python-validity/dbus-service

install -m 0755 "$TMP_DIR/python-validity/bin/validity-sensors-firmware" /usr/local/bin/validity-sensors-firmware
install -m 0755 "$TMP_DIR/python-validity/bin/validity-led-dance" /usr/local/bin/validity-led-dance

install -d -m 0755 /usr/share/python-validity/playground
install -m 0644 "$TMP_DIR/python-validity/scripts/"*.py /usr/share/python-validity/playground/

install -d -m 0755 /etc/python-validity
if [ ! -f /etc/python-validity/dbus-service.yaml ]; then
    install -m 0644 "$TMP_DIR/python-validity/etc/python-validity/dbus-service.yaml" /etc/python-validity/dbus-service.yaml
fi

install -d -m 0755 /etc/dbus-1/system.d
install -m 0644 "$TMP_DIR/python-validity/dbus_service/io.github.uunicorn.Fprint.conf" /etc/dbus-1/system.d/io.github.uunicorn.Fprint.conf

echo "==> [6/8] Downloading and verifying official Lenovo firmware (${LENOVO_FW_BLOB})..."
FW_EXE="$TMP_DIR/nz3gf07w.exe"
curl -fsSL \
    -H "Referer: $LENOVO_FW_URL" \
    -A "Mozilla/5.0 (X11; U; Linux)" \
    -o "$FW_EXE" \
    "$LENOVO_FW_URL"

ACTUAL_SHA512="$(sha512sum "$FW_EXE" | awk '{print $1}')"
if [ "$ACTUAL_SHA512" != "$LENOVO_FW_SHA512" ]; then
    echo "ERROR: Lenovo firmware SHA-512 mismatch!" >&2
    echo "  Expected: $LENOVO_FW_SHA512" >&2
    echo "  Actual:   $ACTUAL_SHA512" >&2
    exit 1
fi

mkdir -p "$TMP_DIR/fw"
innoextract --output-dir "$TMP_DIR/fw" --include "$LENOVO_FW_BLOB" --collisions overwrite "$FW_EXE"
FW_FILE="$(find "$TMP_DIR/fw" -name "$LENOVO_FW_BLOB" -print -quit)"
if [ -z "$FW_FILE" ]; then
    echo "ERROR: Could not locate $LENOVO_FW_BLOB inside Lenovo installer." >&2
    exit 1
fi
install -m 0644 "$FW_FILE" "/usr/share/python-validity/$LENOVO_FW_BLOB"
install -d -m 0755 /var/run/python-validity
install -m 0644 "$FW_FILE" "/var/run/python-validity/$LENOVO_FW_BLOB"

echo "==> [7/8] Redirecting net.reactivated.Fprint to open-fprintd & installing power/sleep rules..."
systemctl stop fprintd.service 2>/dev/null || true
systemctl mask fprintd.service
if ! dpkg-divert --list /usr/share/dbus-1/system-services/net.reactivated.Fprint.service | grep -q "local diversion"; then
    dpkg-divert --local --rename --add /usr/share/dbus-1/system-services/net.reactivated.Fprint.service
fi
install -m 0644 "$CFG_DIR/net.reactivated.Fprint.service" /usr/share/dbus-1/system-services/net.reactivated.Fprint.service

install -m 0644 "$CFG_DIR/open-fprintd.service" /etc/systemd/system/open-fprintd.service
install -m 0644 "$CFG_DIR/python3-validity.service" /etc/systemd/system/python3-validity.service
install -m 0644 "$CFG_DIR/99-synaptics-fingerprint-power.rules" /etc/udev/rules.d/99-synaptics-fingerprint-power.rules
install -m 0755 "$CFG_DIR/99-validity-fingerprint" /lib/systemd/system-sleep/99-validity-fingerprint

# Start open-fprintd BEFORE triggering udev so python3-validity registers cleanly.
systemctl daemon-reload
systemctl reload dbus
systemctl enable --now open-fprintd.service

udevadm control --reload-rules
udevadm trigger --subsystem-match=usb --attr-match=idVendor=06cb
systemctl enable --now python3-validity.service

echo "==> [8/8] Configuring native Linux Mint Fingwit PAM (max-tries=${MAX_TRIES})..."
if [ -f /usr/share/pam-configs/fingwit ]; then
    sed -i -E "s/max-tries=[0-9]+/max-tries=${MAX_TRIES}/" /usr/share/pam-configs/fingwit
fi
pam-auth-update --package --enable fingwit

if [ "$ENABLE_LOGIN" -eq 1 ]; then
    install -m 0644 "$CFG_DIR/99_fingwit_login.gschema.override" /usr/share/glib-2.0/schemas/99_fingwit_login.gschema.override
    glib-compile-schemas /usr/share/glib-2.0/schemas/
    echo "  Enabled fingerprint auth for LightDM initial login (org.x.fingwit login-enabled=true)."
else
    rm -f /usr/share/glib-2.0/schemas/99_fingwit_login.gschema.override
    glib-compile-schemas /usr/share/glib-2.0/schemas/
    echo "  Left LightDM initial login password-only (--no-login)."
fi

echo "==> Waiting up to 15s for sensor initialization..."
READY=0
for _ in $(seq 1 15); do
    if systemctl is-active --quiet python3-validity.service && python3 "$BASE_DIR/verify.py" >/dev/null 2>&1; then
        READY=1
        break
    fi
    sleep 1
done

echo ""
if [ "$READY" -eq 1 ]; then
    python3 "$BASE_DIR/verify.py"
    echo ""
    fprintd-list "$TARGET_USER" || true
    echo ""
    echo "SUCCESS! Open Linux Mint's 'Fingerprints' (fingwit) app to enroll your finger(s)."
else
    echo "NOTE: Sensor did not finish initializing within 15s."
    RECENT_LOG="$(journalctl -u python3-validity.service -n 40 --no-pager 2>/dev/null || true)"
    if echo "$RECENT_LOG" | grep -qE "Signature verification failed|ecdh_q|Failed: 0404"; then
        echo ""
        echo "Your sensor still holds pairing keys from a previous Windows/OS install or an"
        echo "incomplete flash state. To reset it cleanly:"
        echo "  1. Shut down completely (not Restart) and unplug power for 10-15 seconds."
        echo "  2. Power on and press F1 to enter ThinkPad UEFI/BIOS."
        echo "  3. Go to Security -> Fingerprint -> Reset Fingerprint Data and confirm."
        echo "  4. Save & Exit (F10) and boot back into Linux Mint."
        echo "On boot, python3-validity will automatically format, pair, and upload firmware."
        echo "Then run: python3 \"$BASE_DIR/verify.py\""
    else
        echo "Recent python3-validity logs:"
        echo "$RECENT_LOG"
    fi
    echo "See TROUBLESHOOTING.md for details."
fi
