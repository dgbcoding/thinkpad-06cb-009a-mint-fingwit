---
name: Bug report / Setup help
about: Report an issue installing or using the 06cb:009a fingerprint reader on Linux Mint
title: "[Bug] "
labels: bug
assignees: ""
---

## Summary
A brief description of what happened and what you expected to happen.

## System Info
- **Laptop model & BIOS version:** (e.g., ThinkPad X1 Yoga 3rd Gen, `N25ET56W`)
- **Linux Mint version:** (e.g., Linux Mint 22.3 Cinnamon)
- **Kernel version (`uname -r`):**
- **Sensor (`lsusb -d 06cb:009a`):**
  ```text
  paste output here
  ```

## Installer Options Used
- [ ] Default (`sudo ./install.sh`)
- [ ] `--no-login`
- [ ] Custom `--max-tries=N` (value: )

## Prior Checks
- [ ] I checked [TROUBLESHOOTING.md](../../blob/main/TROUBLESHOOTING.md)
- [ ] If coming from Windows / another OS, I tried **BIOS → Security → Fingerprint → Reset Fingerprint Data** followed by a full cold shutdown

## Diagnostic Output
### `python3 ./verify.py`
```text
paste output here
```

### `journalctl -u python3-validity.service -b --no-pager`
```text
paste the relevant lines here (remove any serial numbers if you prefer)
```
