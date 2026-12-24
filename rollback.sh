#!/usr/bin/env bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "ERROR: Please run this script with sudo (e.g. sudo ./rollback.sh)." >&2
    exit 1
fi

echo "==> [1/6] Restoring Fingwit PAM defaults and removing LightDM login override..."
if [ -f /usr/share/pam-configs/fingwit ]; then
    sed -i -E 's/max-tries=[0-9]+/max-tries=1/' /usr/share/pam-configs/fingwit || true
fi
pam-auth-update --package --disable fingwit || true
rm -f /usr/share/glib-2.0/schemas/99_fingwit_login.gschema.override
glib-compile-schemas /usr/share/glib-2.0/schemas/

echo "==> [2/6] Removing udev rule and S3 sleep hook..."
rm -f /etc/udev/rules.d/99-synaptics-fingerprint-power.rules
rm -f /lib/systemd/system-sleep/99-validity-fingerprint
udevadm control --reload-rules || true

echo "==> [3/6] Stopping and removing open-fprintd and python3-validity services..."
systemctl disable --now python3-validity.service 2>/dev/null || true
systemctl disable --now open-fprintd.service 2>/dev/null || true
rm -f /etc/systemd/system/python3-validity.service
rm -f /etc/systemd/system/open-fprintd.service

echo "==> [4/6] Restoring stock net.reactivated.Fprint D-Bus service..."
if dpkg-divert --list /usr/share/dbus-1/system-services/net.reactivated.Fprint.service | grep -q "local diversion"; then
    rm -f /usr/share/dbus-1/system-services/net.reactivated.Fprint.service
    dpkg-divert --local --rename --remove /usr/share/dbus-1/system-services/net.reactivated.Fprint.service
fi
systemctl unmask fprintd.service || true
systemctl daemon-reload
systemctl reload dbus || true

echo "==> [5/6] Removing installed driver files and Python packages..."
rm -rf /usr/local/lib/open-fprintd /usr/local/lib/python-validity
rm -f /usr/local/bin/validity-sensors-firmware /usr/local/bin/validity-led-dance
rm -rf /usr/share/python-validity /etc/python-validity /var/run/python-validity
rm -f /etc/dbus-1/system.d/io.github.uunicorn.Fprint.conf
pip3 uninstall -y --break-system-packages open-fprintd python-validity 2>/dev/null || true

echo "==> [6/6] Verifying stock Mint/Ubuntu fingerprint packages..."
dpkg -V fprintd libpam-fprintd libpam-fingwit fingwit || true
echo "==> Rollback complete."
