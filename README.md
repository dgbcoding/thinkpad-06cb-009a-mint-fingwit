# ThinkPad Synaptics `06cb:009a` Fingerprint Reader on Linux Mint 22.3 (OEM-Native Fingwit Integration)

Enable the **Synaptics Metallica MIS Touch (`06cb:009a`)** fingerprint reader on **Linux Mint 22.3 (Zena / Ubuntu 24.04 Noble)** while keeping **Linux Mint's native `fingwit` GUI, `libpam-fingwit`, `libpam-fprintd`, and `fprintd` packages completely intact** for an OEM look and feel across LightDM login, Cinnamon lock screen, `sudo`, and polkit dialogs.

---

## Tested Hardware & OS

| Component | Tested Specification |
| --- | --- |
| Laptop | Lenovo ThinkPad X1 Yoga 3rd Gen (`20LES31D00`, UEFI `N25ET56W`) |
| Sensor | `06cb:009a` Synaptics Metallica MIS Touch Fingerprint Reader (ROM `6.7` build `164`, Flash `W25Q80B`) |
| OS | Linux Mint 22.3 Zena (Ubuntu 24.04 `noble` base) |
| Desktop / DM | Cinnamon 6.6.9 / LightDM 1.30.0 |
| Python / Crypto | Python 3.12.3 / `cryptography 41.0.7` / `libusb 1.0.27` |
| Native packages kept | `fprintd 1.94.3-1`, `libpam-fprintd 1.94.3-1`, `libpam-fingwit 1.1.1+mint22`, `fingwit 1.1.1+mint22` |

> **Other likely compatible ThinkPads:** T480, T480s, X1 Carbon 6th Gen, X280, and other 2018-era ThinkPads that ship with USB ID `06cb:009a` (check with `lsusb -d 06cb:009a`).

---

## Why This Repo Exists

Most online guides for `06cb:009a` tell you to add a third-party PPA and run `sudo apt remove fprintd libpam-fprintd`. On Linux Mint 22.x that **uninstalls `fingwit` and `libpam-fingwit`**, breaking Mint's native **Fingerprints** app and smart PAM guardrails (SSH/remote-session detection, encrypted-home safety, etc.).

Instead, this repo:
1. **Keeps all stock Mint/Ubuntu packages untouched** (`fprintd`, `libpam-fprintd`, `libpam-fingwit`, `fingwit`).
2. Uses **`dpkg-divert`** on `/usr/share/dbus-1/system-services/net.reactivated.Fprint.service` + **`systemctl mask fprintd.service`** to route `net.reactivated.Fprint` cleanly to a patched **`open-fprintd`**.
3. Fetches pinned upstream commits of `uunicorn/open-fprintd` and `uunicorn/python-validity` and applies **verified, minimal patches** covering both Mint/Fingwit compatibility and real-world `06cb:009a` bugs.
4. Downloads the official Lenovo firmware package (`nz3gf07w.exe`) directly from Lenovo's servers, verifies its **SHA-512 checksum**, and extracts `6_07f_lenovo_mis_qm.xpfwext` locally (no proprietary binaries are stored in this repo).

---

## What the Patches & Configs Fix

### `patches/open-fprintd-fingwit.patch`
*(applied to `uunicorn/open-fprintd` @ `b7073730bccca36e84484e3fcb4f8253ea038d07`)*
- Exposes typed `a{sv}` D-Bus properties on `net.reactivated.Fprint.Device`:
  - `name`: `'Synaptics Metallica MIS Touch Fingerprint Reader'` (displayed in Fingwit's header bar)
  - `scan-type`: `'press'`
  - `num-enroll-stages`: `7`
- Adds the singular **`DeleteEnrolledFinger(finger_name)`** D-Bus method required by `/usr/bin/fingwit` (upstream `open-fprintd` only implemented `DeleteEnrolledFingers` / `DeleteEnrolledFingers2`).
- Forwards `ListEnrolledFingers` exceptions cleanly to `errback(e)` and guards against calls while `self.target is None`.
- Replaces deprecated `GObject.MainLoop()` with `GLib.MainLoop()`.
- Strips `data_files` from `setup.py` so `pip3 install --no-deps` never overwrites stock Mint/Ubuntu D-Bus files.

### `patches/python-validity-06cb-009a.patch`
*(applied to `uunicorn/python-validity` @ `a6bbc21dce7b8b3c3cd92378a0b2579a2fb45920`)*
- Implements single-finger **`DeleteEnrolledFinger(user, finger_name)`** via `db.del_record(dbid)` to match Fingwit's UI.
- Fixes an undefined `winbio_name` bug in `EnrollStart` error logging.
- Includes key fixes from upstream **PR #290 / Issue #272**:
  - Reorders `open_common()` so `usb.send_init()` runs **before** `init_flash()` (prevents protected-flash timeouts on `06cb:009a`).
  - Retries transient busy statuses (`0x0104`, `0x0401`) and timeouts during initialization, and does not assert on `init_hardcoded` when firmware is not yet loaded.
  - Treats short (`< 14` byte) `0x3e` replies as an uninitialized flash instead of crashing on `struct.unpack()`.
  - Adds bounded USB reset/re-open recovery (`_open_with_recovery`) and proper `init.resume()`.
  - Handles `CancelledException` cleanly without noisy tracebacks.
- Includes the USB toggle fix from upstream **PR #294**:
  - Only calls `dev.set_configuration()` when configuration `1` is not already active (prevents host-only data toggle desync causing `USBTimeoutError [Errno 110]` / `Failed: 0404`).
- Persists firmware lookup to `/usr/share/python-validity/6_07f_lenovo_mis_qm.xpfwext` (survives reboots; falls back to `/var/run/python-validity/`).
- Uses `os.makedirs(..., exist_ok=True)` in `init_data_dir.py`.

### System Hardening & Mint Integration (`config/`)
- **USB autosuspend disabled** for `06cb:009a` (`99-synaptics-fingerprint-power.rules` sets `power/control="on"`).
- **S3 `deep` suspend/resume hook** (`/lib/systemd/system-sleep/99-validity-fingerprint`) cleanly restarts `python3-validity.service` on wake.
- **`systemd` rate limits** on `python3-validity.service` (`StartLimitIntervalSec=120`, `StartLimitBurst=5`) so it never crash-loops infinitely.
- **LightDM login enabled** via system-wide GSettings override (`99_fingwit_login.gschema.override` sets `org.x.fingwit login-enabled=true`). Disable with `--no-login` if you prefer password-only initial boot to unlock GNOME Keyring automatically.
- **Smooth retry behavior:** updates `/usr/share/pam-configs/fingwit` from `max-tries=1` to `max-tries=3` (customizable via `--max-tries=N`) so a single missed tap doesn't immediately drop you to a password prompt.

---

## Quick Start

1. **Confirm you have the `06cb:009a` sensor:**
   ```bash
   lsusb -d 06cb:009a
   ```
   Expected output contains `ID 06cb:009a Synaptics, Inc. Metallica MIS Touch Fingerprint Reader`.

2. **Clone and run the installer:**
   ```bash
   git clone https://github.com/dgbcoding/thinkpad-06cb-009a-mint-fingwit.git
   cd thinkpad-06cb-009a-mint-fingwit
   sudo ./install.sh
   ```
   Optional flags:
   - `sudo ./install.sh --no-login` — keep LightDM initial login password-only (GNOME Keyring unlocks automatically on boot; fingerprint still works for lock screen, `sudo`, and polkit).
   - `sudo ./install.sh --max-tries=5` — allow 5 scan attempts before password fallback (default: `3`).

3. **If the sensor was previously paired with Windows / another OS:**
   `install.sh` will detect `Signature verification failed` / `ecdh_q` / `0404` and print exact instructions. In short:
   1. **Shut down completely** (not Restart) and unplug power for 10–15 seconds.
   2. Power on, press **F1** to enter ThinkPad UEFI/BIOS.
   3. Navigate to **Security → Fingerprint → Reset Fingerprint Data** and confirm.
   4. Press **F10** to save & exit and boot back into Linux Mint.
   
   On boot, `python3-validity.service` will automatically format, pair, upload firmware, and calibrate the sensor.

4. **Verify health:**
   ```bash
   python3 ./verify.py
   fprintd-list "$USER"
   ```

5. **Enroll your fingerprints using Mint's native GUI:**
   Open **Fingerprints** (`fingwit`) from the Cinnamon menu (or run `fingwit` in a terminal). It will display **Synaptics Metallica MIS Touch Fingerprint Reader** in the header bar. Pick a finger and rest it flat for ~0.5s across ~7 scans, shifting slightly each time.
   
   *(CLI alternative: `fprintd-enroll -f right-index-finger` and verify with `fprintd-verify`.)*

6. **Test all prompts:**
   - **Terminal `sudo`:** `sudo -k && sudo true`
   - **Lock screen:** `Ctrl+Alt+L`
   - **LightDM login:** log out or reboot (if enabled)
   - **Suspend/Resume:** close lid / suspend and wake

---

## Rollback

To cleanly remove everything, restore stock `fprintd.service` and `net.reactivated.Fprint.service`, revert `max-tries=1`, and verify all Mint/Ubuntu packages:

```bash
sudo ./rollback.sh
```

---

## Known Caveats

- **GNOME Keyring on initial boot:** When logging into LightDM with a fingerprint, your login keyring does not receive your password, so apps like Chrome/VS Code may prompt once to unlock it. Pass `--no-login` to `install.sh` if you prefer password-only initial login and fingerprint everywhere else.
- **`libpam-fingwit` updates:** A future package update to `libpam-fingwit` may overwrite `/usr/share/pam-configs/fingwit` back to `max-tries=1`. Re-apply with:
  ```bash
  sudo sed -i 's/max-tries=1/max-tries=3/' /usr/share/pam-configs/fingwit && sudo pam-auth-update --package
  ```
- **Match accuracy tips:** The `06cb:009a` touch sensor is small. Rest the finger pad flat for ~0.5s rather than tapping rapidly, and enroll 2–3 fingers (e.g., index + thumb) for convenience.

---

## Repository Contents

```text
.
├── install.sh                                  # Self-contained, idempotent installer
├── rollback.sh                                 # Clean full rollback + dpkg -V check
├── verify.py                                   # Read-only Fingwit D-Bus/PAM/USB verifier
├── TROUBLESHOOTING.md                          # Real-world 06cb:009a error solutions
├── LICENSE                                     # MIT License
├── config/
│   ├── open-fprintd.service                    # systemd unit for open-fprintd
│   ├── python3-validity.service                # systemd unit (with StartLimit rate cap)
│   ├── net.reactivated.Fprint.service          # D-Bus activation override
│   ├── 99-synaptics-fingerprint-power.rules    # udev rule (power/control="on" + auto-start)
│   ├── 99-validity-fingerprint                 # S3 sleep/wake restart hook
│   └── 99_fingwit_login.gschema.override       # Enables org.x.fingwit login-enabled
└── patches/
    ├── open-fprintd-fingwit.patch              # Fingwit D-Bus properties + DeleteEnrolledFinger
    └── python-validity-06cb-009a.patch         # PR #290, PR #294, DeleteEnrolledFinger, persistent fw
```

---

## Credits & Licensing

- [`uunicorn/open-fprintd`](https://github.com/uunicorn/open-fprintd) (GPL-2.0) and [`uunicorn/python-validity`](https://github.com/uunicorn/python-validity) (MIT)
- Community fixes referenced in `uunicorn/python-validity` [Issue #272](https://github.com/uunicorn/python-validity/issues/272), [PR #290](https://github.com/uunicorn/python-validity/pull/290), and [PR #294](https://github.com/uunicorn/python-validity/pull/294)
- Linux Mint [`xapp-project/fingwit`](https://github.com/xapp-project/fingwit)
- Firmware `nz3gf07w.exe` / `6_07f_lenovo_mis_qm.xpfwext` is © Lenovo / Synaptics and is downloaded directly from Lenovo at install time — never redistributed here.
- Scripts, configs, and documentation in this repository are licensed under the [MIT License](LICENSE).
