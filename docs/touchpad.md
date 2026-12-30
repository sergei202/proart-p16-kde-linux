# Touchpad

The clickpad is a PixArt `093A:4F01` on I2C HID, ACPI node `3030443150435341:00`. It is 145 × 94 mm, a haptic buttonpad, and `hid-multitouch` binds it as a Windows Precision Touchpad (`MT_CLS_WIN_8`). That class sets `export_all_inputs`, so the kernel creates one input device per HID application. libinput 1.31.1 on this machine does not drop the extras.

Checked on 2026-11-26 and 2026-12-07 with KDE Plasma on Wayland, libinput 1.31.1, and kernel `7.3.0-p16`. Ignoring the two extra devices stopped one way the cursor jumped. The touchpad's own contacts still moved it while typing until the keyboard was marked internal, which is what makes disable-while-typing attach.

## Three devices, one pad

| Input name | What it is |
| --- | --- |
| `3030443150435341:00 093A:4F01 Touchpad` | The pad. Contacts, `BTN_LEFT`, palm detection, and the haptic axis (`ABS_VOLUME`). |
| `3030443150435341:00 093A:4F01 Mouse` | A legacy relative pointer: `REL_X`, `REL_Y`, wheel, left and right buttons. No palm detection. |
| `3030443150435341:00 093A:4F01 UNKNOWN` | A second contact stream. udev tags it as a touchscreen, so a palm contact warps the pointer. |

The input numbers (`input16`, `event6`, and so on) change across boots. Match the name. KDE lists the Mouse device in `~/.config/kcminputrc` as `[Libinput][2362][20225][3030443150435341:00 093A:4F01 Mouse]` (`0x093A` is 2362, `0x4F01` is 20225) with `Enabled=true`.

Only the Touchpad device is needed. The other two are extra reports from the same chip, kept for operating systems that do not understand the touchpad collection. Movement, clicks, and scrolling already come from the Touchpad device.

## Why typing moves the cursor

The Mouse report sends relative motion with no palm check, and the UNKNOWN report is tagged as a touchscreen, so a palm contact warps the pointer. Those two are ignored by the udev rule below.

The remaining jumps come from the Touchpad device. KDE has disable-while-typing turned on (`DisableWhileTyping=true` in `~/.config/kcminputrc`), and libinput drops pointer motion while that is active. It only activates for a keyboard tagged internal. This keyboard is I2C `0B05:4B42`, a different device from the PixArt pad. libinput's generic rules tag PS/2 keyboards internal and Bluetooth keyboards external, and they say nothing about I2C. With no tag, disable-while-typing never sees a key, so a palm or a contact that teleports still moves the cursor. libinput logs the teleports as `kernel bug: Touch jump detected and discarded` on the Touchpad device. It drops the ones that happen inside 30 ms and still applies a move when the reports are further apart.

The same pattern is already in `/usr/share/libinput/50-system-asus.quirks` for ASUS USB keyboards whose id differs from the touchpad. This machine needs the I2C equivalent in `/etc/libinput/local-overrides.quirks`:

```
[ASUS ProArt P16 H7607BA Keyboard]
MatchUdevType=keyboard
MatchBus=i2c
MatchVendor=0x0B05
MatchProduct=0x4B42
AttrKeyboardIntegration=internal
```

The copy in the repo is `quirks/proart-keyboard.quirks`. libinput reads the quirk when the session opens the devices, so log out and back in after adding it. `libinput quirks list` on the keyboard event node should then show `AttrKeyboardIntegration=internal`.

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
