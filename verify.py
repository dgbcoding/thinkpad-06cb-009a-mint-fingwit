#!/usr/bin/env python3
"""Read-only verification mirroring Linux Mint's /usr/bin/fingwit D-Bus calls."""
import glob
import os
import re
import sys
import xml.etree.ElementTree as ET
import gi

gi.require_version('Gio', '2.0')
from gi.repository import Gio

REQUIRED_METHODS = {
    'Claim',
    'Release',
    'ListEnrolledFingers',
    'EnrollStart',
    'EnrollStop',
    'DeleteEnrolledFinger',
    'DeleteEnrolledFingers2',
    'VerifyStart',
    'VerifyStop',
}


def check_usb_power():
    for path in sorted(glob.glob('/sys/bus/usb/devices/*')):
        vid_p = os.path.join(path, 'idVendor')
        pid_p = os.path.join(path, 'idProduct')
        if os.path.isfile(vid_p) and os.path.isfile(pid_p):
            with open(vid_p, encoding='utf-8') as f:
                vid = f.read().strip()
            with open(pid_p, encoding='utf-8') as f:
                pid = f.read().strip()
            if vid == '06cb' and pid == '009a':
                ctl_p = os.path.join(path, 'power', 'control')
                ctl = open(ctl_p, encoding='utf-8').read().strip() if os.path.isfile(ctl_p) else 'unknown'
                print(f"  USB 06cb:009a ({os.path.basename(path)}): power/control={ctl}")
                return ctl == 'on'
    print("  USB 06cb:009a: NOT FOUND")
    return False


def main():
    bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    mgr = Gio.DBusProxy.new_sync(
        bus, Gio.DBusProxyFlags.NONE, None,
        'net.reactivated.Fprint',
        '/net/reactivated/Fprint/Manager',
        'net.reactivated.Fprint.Manager',
        None,
    )

    devices = mgr.call_sync('GetDevices', None, Gio.DBusCallFlags.NONE, -1, None).unpack()[0]
    print(f"GetDevices(): {devices}")
    if not devices:
        print("FAIL: No fingerprint devices returned by Manager.GetDevices()")
        return 1

    dev_path = devices[0]
    dev = Gio.DBusProxy.new_sync(
        bus, Gio.DBusProxyFlags.NONE, None,
        'net.reactivated.Fprint',
        dev_path,
        'net.reactivated.Fprint.Device',
        None,
    )

    name = dev.get_cached_property('name')
    scan_type = dev.get_cached_property('scan-type')
    stages = dev.get_cached_property('num-enroll-stages')
    print(f"  name: {name.get_string() if name else None}")
    print(f"  scan-type: {scan_type.get_string() if scan_type else None}")
    print(f"  num-enroll-stages: {stages.unpack() if stages else None}")
    if not name or not name.get_string():
        print("FAIL: Missing or empty 'name' property")
        return 1
    if not scan_type or not scan_type.get_string():
        print("FAIL: Missing or empty 'scan-type' property")
        return 1

    intro = Gio.DBusProxy.new_sync(
        bus, Gio.DBusProxyFlags.NONE, None,
        'net.reactivated.Fprint',
        dev_path,
        'org.freedesktop.DBus.Introspectable',
        None,
    )
    xml_text = intro.call_sync('Introspect', None, Gio.DBusCallFlags.NONE, -1, None).unpack()[0]
    root = ET.fromstring(xml_text)
    methods = set()
    for iface in root.findall('interface'):
        if iface.attrib.get('name') == 'net.reactivated.Fprint.Device':
            for m in iface.findall('method'):
                methods.add(m.attrib.get('name'))

    missing = sorted(REQUIRED_METHODS - methods)
    print(f"  missing methods: {missing}")
    if missing:
        print(f"FAIL: Missing required D-Bus methods: {missing}")
        return 1

    with open('/etc/pam.d/common-auth', 'r', encoding='utf-8') as f:
        pam_text = f.read()
    has_fingwit = 'pam_fingwit.so' in pam_text
    has_fprintd = 'pam_fprintd.so' in pam_text
    has_unix = 'pam_unix.so' in pam_text
    mt = re.search(r'pam_fprintd\.so[^\n]*max-tries=(\d+)', pam_text)
    max_tries = mt.group(1) if mt else 'default'
    print(f"  PAM common-auth: pam_fingwit={has_fingwit}, pam_fprintd={has_fprintd} (max-tries={max_tries}), pam_unix={has_unix}")
    if not (has_fingwit and has_fprintd and has_unix):
        print("FAIL: PAM common-auth missing expected module(s)")
        return 1

    source = Gio.SettingsSchemaSource.get_default()
    if source and source.lookup('org.x.fingwit', True):
        login_enabled = Gio.Settings(schema_id='org.x.fingwit').get_boolean('login-enabled')
        print(f"  org.x.fingwit login-enabled: {login_enabled}")
    else:
        print("  org.x.fingwit schema: not found")

    power_ok = check_usb_power()
    if not power_ok:
        print("WARN: USB 06cb:009a power/control is not 'on' (autosuspend may interfere).")

    print("PASS: Fingwit-compatible D-Bus interface and PAM configuration verified.")
    return 0


if __name__ == '__main__':
    sys.exit(main())
