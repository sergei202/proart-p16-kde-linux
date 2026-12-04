# Touchpad

The clickpad is a PixArt `093A:4F01` on I2C HID, ACPI node `3030443150435341:00`. It is 145 × 94 mm, a haptic buttonpad, and `hid-multitouch` binds it as a Windows Precision Touchpad (`MT_CLS_WIN_8`). That class sets `export_all_inputs`, so the kernel creates one input device per HID application. libinput 1.31.1 on this machine does not drop the extras.

Checked on 2026-11-26 with KDE Plasma on Wayland and kernel `7.3.0-p16`. Ignoring the two extra devices stopped the cursor jumping during typing. Clicks, tapping, two-finger scrolling, and the haptic click stayed on the Touchpad device.

## Three devices, one pad

| Input name | What it is |
| --- | --- |
| `3030443150435341:00 093A:4F01 Touchpad` | The pad. Contacts, `BTN_LEFT`, palm detection, and the haptic axis (`ABS_VOLUME`). |
| `3030443150435341:00 093A:4F01 Mouse` | A legacy relative pointer: `REL_X`, `REL_Y`, wheel, left and right buttons. No palm detection. |
| `3030443150435341:00 093A:4F01 UNKNOWN` | A second contact stream. udev tags it as a touchscreen, so a palm contact warps the pointer. |

The input numbers (`input16`, `event6`, and so on) change across boots. Match the name. KDE lists the Mouse device in `~/.config/kcminputrc` as `[Libinput][2362][20225][3030443150435341:00 093A:4F01 Mouse]` (`0x093A` is 2362, `0x4F01` is 20225) with `Enabled=true`.

Only the Touchpad device is needed. The other two are extra reports from the same chip, kept for operating systems that do not understand the touchpad collection. Movement, clicks, and scrolling already come from the Touchpad device.

## Why typing moves the cursor

Palm detection and "disable while typing" apply only to the Touchpad device. After a few sentences a palm rests on the pad. The Mouse report then sends relative motion with no palm check, and the UNKNOWN report, treated as a touchscreen, warps the pointer to the contact. The next characters land in the wrong place, or a click selects text and the next key replaces it.

## Pressure

The pad reports a pressure of about 80–120 on a declared range of 0–65535. libinput starts a touch at about 10% of that range, so it never sees a finger. `/etc/libinput/local-overrides.quirks` hides the pressure axes on the touchpad interface. Touches are then detected by contact tracking:

```
[ASUS ProArt P16 H7607BA Touchpad]
MatchBus=i2c
MatchVendor=0x093A
MatchProduct=0x4F01
MatchUdevType=touchpad
AttrEventCode=-ABS_MT_PRESSURE;-ABS_PRESSURE;
```

`MatchUdevType=touchpad` means this does not affect the Mouse or UNKNOWN devices. The kernel also lists `093A:4F01` (and the P14's `4F02`) in `mt_pressurepad_ids` in `drivers/hid/hid-multitouch.c`.

## Keeping the extra devices ignored

To confirm for the current boot, inhibit by name. This resets at the next reboot:

```sh
for n in /sys/class/input/input*; do
  name=$(cat "$n/name")
  case "$name" in
    *"093A:4F01 Mouse"*|*"093A:4F01 UNKNOWN"*)
      echo 1 | sudo tee "$n/inhibited" >/dev/null
      ;;
  esac
done
```

Write `0` instead of `1` to turn them back on.

To keep them ignored, install:

```sh
sudo tee /etc/udev/rules.d/90-proart-touchpad.rules >/dev/null <<'EOF'
SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="3030443150435341:00 093A:4F01 Mouse", ENV{LIBINPUT_IGNORE_DEVICE}="1"
SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="3030443150435341:00 093A:4F01 UNKNOWN", ENV{LIBINPUT_IGNORE_DEVICE}="1"
EOF
sudo udevadm control --reload
```

`LIBINPUT_IGNORE_DEVICE` is read when the session opens the device, so log out and back in. The kernel still receives the reports; only libinput skips them. Haptic clicks are driven from the Touchpad device, which this rule leaves alone.
