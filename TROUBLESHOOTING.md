# Troubleshooting `06cb:009a` on Linux Mint 22.3

Every issue documented here was encountered and verified on a real ThinkPad X1 Yoga 3rd (`06cb:009a`) running Linux Mint 22.3 Zena.

---

## 1. `Exception: Signature verification failed. This device was probably paired with another computer.`

**Cause:** The Synaptics sensor holds encrypted pairing keys from a previous Windows Hello install or another OS/motherboard pairing.

**Fix:**
1. **Shut down completely** (not Restart) and unplug the AC adapter for 10–15 seconds.
2. Power on and press **F1** to enter ThinkPad UEFI/BIOS.
3. Go to **Security → Fingerprint → Reset Fingerprint Data** and confirm.
4. Press **F10** to save & exit and boot into Linux Mint.

With this repo's patched `python-validity`, the sensor will automatically format, pair, upload `6_07f_lenovo_mis_qm.xpfwext`, and calibrate on boot. Verify with:

```bash
journalctl -u python3-validity.service -b --no-pager
python3 ./verify.py
```

---

## 2. `AttributeError: 'Tls' object has no attribute 'ecdh_q'`

**Cause:** Partition 1 (the TLS certificate/ECDH key store) is blank (`0xff` bytes) while the 5-partition table header still exists—typically after an interrupted `init_flash()` or after a partial reset. Because `init_flash()` returns early whenever `len(info.partitions) > 0`, warm software resets (`factory-reset.py`) won't rewrite partition 1.

**Fix:** Perform the exact **BIOS Reset Fingerprint Data + full cold shutdown** procedure in #1 above. That clears the partition table completely so `init_flash()` can format and populate partition 1 cleanly on the next boot.

---

## 3. `usb.core.USBTimeoutError: [Errno 110] Operation timed out`

**Common causes:**
1. The sensor was left mid-initialization after a prior exception (most commonly `Signature verification failed`).
2. `dev.set_configuration()` reset host-only USB data toggles (fixed in `patches/python-validity-06cb-009a.patch` via PR #294).
3. `init_flash()` ran before `usb.send_init()` (fixed in `patches/python-validity-06cb-009a.patch` via PR #290 / Issue #272).

**Fix:**
- Ensure you installed with this repo's patched `./install.sh`.
- If the sensor is temporarily wedged, perform a full cold shutdown (power off + unplug 10s) or reset it via sysfs:
  ```bash
  sudo systemctl stop python3-validity.service
  echo 0 | sudo tee /sys/bus/usb/devices/<bus-port>/authorized
  sleep 2
  echo 1 | sudo tee /sys/bus/usb/devices/<bus-port>/authorized
  sleep 2
  sudo systemctl start python3-validity.service
  ```
  *(Find `<bus-port>` with `python3 ./verify.py` — e.g., `1-9`.)*

---

## 4. `usb.core.USBError: [Errno 16] Resource busy`

**Cause:** Another process briefly claimed the USB device (commonly `fwupd` probing USB devices right after re-enumeration, or an old `dbus-service` still running).

**Fix:**
```bash
sudo systemctl stop fwupd.service python3-validity.service
sudo pkill -9 -f '/usr/local/lib/python-validity/dbus-service' || true
sleep 1
sudo systemctl start python3-validity.service fwupd.service
```

---

## 5. `Failed: 0404`, `Failed: 0315`, or `Failed: 0104` / `0401`

- **`0104` / `0401`:** Transient "busy" status immediately after wake/reset. Handled automatically by `cmd_retry_busy()` in our PR #290 patch.
- **`0315`:** Sensor TLS/flash state desync (usually after an interrupted flash write or resume before USB settled). Restart `python3-validity.service` or do a cold shutdown + BIOS reset if persistent.
- **`0404`:** Returned by `partition_flash()` (`0x4f`) if sent while a 5-partition table already exists. Also can appear if USB data toggles are out of sync (fixed by PR #294).

---

## 6. Lock screen asks for my password after tapping the fingerprint reader

**Cause:** Linux Mint's default `/usr/share/pam-configs/fingwit` sets `max-tries=1`. A single unrecognized scan immediately drops PAM to `pam_unix.so` (password).

**Check:**
```bash
grep pam_fprintd /etc/pam.d/common-auth
journalctl -u python3-validity.service -b -n 30 --no-pager
```
If you see `Finger not recognized`, the scan was just a missed tap.

**Fix:**
1. This repo's installer sets `max-tries=3` automatically (change anytime with `sudo sed -i -E 's/max-tries=[0-9]+/max-tries=3/' /usr/share/pam-configs/fingwit && sudo pam-auth-update --package`).
2. Rest your finger flat on the sensor for ~0.5 seconds instead of a quick tap.
3. Re-enroll the finger in **Fingerprints (`fingwit`)**, shifting your finger pad slightly across the 7 scans.

---

## 7. Sensor stops responding after suspend/resume

1. Confirm USB autosuspend is disabled:
   ```bash
   python3 ./verify.py
   ```
   Look for `power/control=on`.
2. Confirm the sleep hook is installed and executable:
   ```bash
   ls -l /lib/systemd/system-sleep/99-validity-fingerprint
   ```
3. Check logs after waking:
   ```bash
   journalctl -u python3-validity.service -b -n 30 --no-pager
   ```
   On wake you should see `python3-validity.service` stop and restart cleanly, loading calibration data in ~1 second (`Calibration data loaded from a file.`).

---

## 8. Fingwit shows "No fingerprint device detected"

Run:
```bash
python3 ./verify.py
systemctl status open-fprintd.service python3-validity.service --no-pager
```
Verify:
- `open-fprintd.service` and `python3-validity.service` are both `active (running)`.
- `fprintd.service` is `masked` (`systemctl is-enabled fprintd.service`).
- `verify.py` reports non-empty `name` and `scan-type` properties and `missing methods: []`.

---

## 9. `validity-sensors-firmware` fails or URL is unreachable

`install.sh` downloads `nz3gf07w.exe` directly from Lenovo and checks SHA-512 `a4a4e605...c807cd`. If Lenovo moves the file in the future, locate `6_07f_lenovo_mis_qm.xpfwext` inside Lenovo's official ThinkPad Synaptics fingerprint driver installer using `innoextract`, verify its checksum, and place it at `/usr/share/python-validity/6_07f_lenovo_mis_qm.xpfwext`.
