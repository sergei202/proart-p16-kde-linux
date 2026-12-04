# proart-p16-kde-linux

Linux on the ASUS ProArt P16 **H7607BA**, the ARM64 model with the NVIDIA N1X (RTX Spark). Tested on Kubuntu 26.04 with KDE Plasma. The same kernel runs on Ubuntu. None of this applies to the AMD/x86 ProArt P16.

[LeonMarzollDev/proart-p16-linux](https://github.com/LeonMarzollDev/proart-p16-linux) is the bring-up for this laptop: battery, speakers, keyboard and a suspend that wakes, on Ubuntu's 7.0 kernel. That suspend draws about 12 W, the fans stay on, and a full battery lasts about 8 hours asleep. After a few minutes the microphone, headphone jack and tweeters can stay dead until reboot.

This repository is the next step. It builds the Linux 7.3 kernel that reaches the firmware's Standby-DRIPS state and draws about 1.5 W, so a full battery lasts about 65 hours asleep. Audio still works afterwards when that project's sleep hook is left enabled. It also restores KDE's charge limit at boot, which Plasma applies for the current boot only.

| | His 7.0 setup | This kernel |
| --- | --- | --- |
| Suspend | Wakes, about 12 W, fans stay on | Standby-DRIPS, about 1.5 W |
| Audio after a long sleep | Microphone, jack and tweeters can die until reboot | Speakers, microphone and jack still work |
| Desktop | GNOME on Ubuntu | KDE Plasma on Kubuntu |

Install his project through the audio step first (`install/03-audio.sh` and `optional/sleep-audio.sh`). Then build the kernel here.

## What this builds on

- [johannhartmann/asus-proart-p16-rtx-spark-linux](https://github.com/johannhartmann/asus-proart-p16-rtx-spark-linux): the 86-patch Linux 7.3 series for this laptop, including the low-power sleep work (derived from NVIDIA's NV-Kernels), the embedded controller, battery, audio, and keyboard drivers. That project targets Arch/Omarchy. The kernel here is that series, unchanged, built and installed beside Ubuntu's kernels.
- [LeonMarzollDev/proart-p16-linux](https://github.com/LeonMarzollDev/proart-p16-linux): the bring-up this kernel is installed on top of. Speaker firmware, the `proart-audio` module and its sleep hook come from there.

This repository adds a config based on Ubuntu's `linux-nvidia`, a NVIDIA driver fix for Linux 7.3, a touchscreen quirk, a KDE charge-limit service, two scripts that build and install the result next to the existing kernels, and the test notes.

## Status

Tested on one H7607BA with BIOS 303, Kubuntu 26.04.1 (KDE Plasma) and NVIDIA driver 615.71.09:

| | |
| --- | --- |
| Sleep (s2idle) | Reaches Standby-DRIPS; 1.51 Wh over a one-hour sleep on battery, about 1.5 W |
| After wake | Speakers, microphone, headphone jack, Wi-Fi, GPU, keyboard and backlight all work |
| Battery and AC | Reported by the series' drivers; Ubuntu's `proart-battery` module is not needed |
| Touchscreen | Works; its phantom pen battery is hidden |

Limits reported by the series: RTC alarms do not wake the laptop, one USB receiver caused an early wake, and USB4 docks and external displays are untested. The firmware's `deep` sleep (PSCI system suspend) never wakes on this BIOS and is not used. Hibernation does not work: the N1X GPU firmware loses its state across power-off. The attempts are documented in [CHANGES.md](CHANGES.md).

## Requirements

- An H7607BA already running Kubuntu or Ubuntu 26.04 with Ubuntu's `linux-nvidia` 7.0 kernel, set up with [LeonMarzollDev/proart-p16-linux](https://github.com/LeonMarzollDev/proart-p16-linux) through the audio step (`install/03-audio.sh`, which installs the speaker firmware and the `proart-audio` source), plus its `optional/sleep-audio.sh` hook. Its battery and keyboard modules are not used on 7.3.
- The kernel command line must include `acpi_osi="!Windows 2022"` (that guide sets it).
- NVIDIA's open kernel module source, `nvidia-kernel-source-615-open`, matching your installed NVIDIA userspace driver.
- Secure Boot off. The kernel and modules are signed with a key generated during the build, not one shim trusts.
- About 40 GB of free disk space and about 25 minutes on the 20-core N1X.
- Build packages:

```sh
sudo apt install build-essential bc bison flex libssl-dev libelf-dev libncurses-dev \
    dwarves zstd cpio kmod rsync gnupg curl git python3 \
    rustc rust-src rustfmt bindgen libclang-dev
```

## Build and install

```sh
git clone https://github.com/sergei202/proart-p16-kde-linux.git
cd proart-p16-kde-linux
./build-7.3.sh
pkexec "$PWD/install-7.3.sh" --default
```

`build-7.3.sh` runs as your user. It downloads Linux 7.3 from kernel.org and checks its signature against the kernel.org release keys. It fetches the patch series at a pinned commit, applies it with no fuzz, along with the series' speaker routing patch, `patches/hid-ilitek-5554-ignore-pen-battery.patch`, and `patches/hid-asus-4b42-brightness-keys.patch`. It starts from Ubuntu's `/boot/config-*-nvidia`, adds `p16-sleep-7.3.fragment`, checks every fragment setting survived, and runs the series' source tests. Then it builds the kernel, the NVIDIA open modules from `/usr/src/nvidia-*` (with `patches/nvidia-615.71.09-linux-7.3-dmem-cgroup.patch`), and `proart_audio`. Everything goes in `upstream/`. Running it again reuses the finished steps and rebuilds only what changed.

`install-7.3.sh` installs the kernel as `7.3.0-p16` beside your existing kernels: modules, initramfs and a GRUB entry. `--default` makes it the saved GRUB default. Without it, choose "Ubuntu, with Linux 7.3.0-p16" under Advanced options. Your Ubuntu kernels stay installed and bootable. Run it again after a rebuild.

`pkexec` starts in `/root`, so give it the script's absolute path. During `update-initramfs`, `flash-kernel` prints an error for a kernel that is not a Debian package. The initramfs has already been written by then, and the script checks it.

## Check it

After rebooting into `7.3.0-p16`:

```sh
journalctl -k -b | grep -E 'P16 coordinated|LPS0 EC'
cat /sys/power/mem_sleep
```

You should see `P16 coordinated automatic admission: OSLPI_ack=1 cached_PSCI_OSI=1 platform_gate=1`, `P16 coordinated suspend-only admission: 20 CPUs, 3 parent levels, 7 compositions`, `LPS0 EC sleep notifications enabled`, and `[s2idle]`. Lines with `P16 coordination blocked`, `private hierarchy refused`, or `hierarchical LPI activation failed` mean the low-power path is off. The kernel parameter `acpi.n1x_coordinated_s2idle=0` turns it off deliberately.

To measure sleep, unplug the charger and wait until the battery reads 98 % or less. The firmware reports the last 0.5 % below full as exactly 100 %, and after a long charge it can stay there for several minutes on battery. Then record the energy before suspending and again after waking:

```sh
echo "$(date +%T) $(cat /sys/class/power_supply/BAT0/energy_now) $(cat /sys/class/power_supply/BAT0/capacity)%"
```

The drop in microwatt-hours divided by the hours asleep, divided by 1,000,000, is the average draw in watts. Sleep for at least an hour; at 1.5 W a short sleep moves the gauge too little. `/sys/class/power_supply/BAT0/power_now` is the awake draw in microwatts. Both read a few percent low, because the firmware scales them by the battery's design voltage rather than its actual voltage.

To confirm the platform state was reached, as root:

```sh
grep -H . /sys/kernel/debug/pm_genpd/ACPI0010:65536/idle_states
```

A non-zero `S2idle` count on `Standby-DRIPS` means that state was entered. Its time columns stay at 0 because no residency counter is wired up.

## Going back

Choose a 7.0 kernel under Advanced options in GRUB. GRUB lists the newest kernel first, so 7.3 stays the top entry while it is installed. To make Ubuntu's kernel the default again:

```sh
uuid=$(findmnt -no UUID /)
sudo grub-set-default "gnulinux-advanced-$uuid>gnulinux-7.0.0-1025-nvidia-advanced-$uuid"
```

To remove 7.3 completely:

```sh
sudo rm -rf /lib/modules/7.3.0-p16 /boot/*-7.3.0-p16
sudo update-grub
```

## Charge limit (KDE)

The firmware does not remember the "Stop charging at" percentage, and the kernel driver cannot read it back. KDE applies the value only for the current boot, so after a reboot the battery charges to full again.

`proart-charge-limit.service` writes the limit at boot and again after resume. The percentage is `CHARGE_LIMIT` in `/etc/proart-charge-limit` (80 unless you change it). After editing that file, `systemctl restart proart-charge-limit.service` applies it.

```sh
pkexec "$PWD/install-charge-limit.sh"
```

## Notes

- Keep Ubuntu's DKMS `proart-battery` and `hid-asus-proart` modules away from 7.3. The series has its own drivers for the battery, embedded controller and keyboard. `install-7.3.sh` links `/lib/modules/7.3.0-p16/build`, so a later DKMS rebuild for all kernels could build them for 7.3 too. `dkms status` shows what was built.
- Keep the `proart-audio` sleep hook (`/usr/lib/systemd/system-sleep/proart-audio`) enabled. It keeps the audio power domain on during sleep. Without it the microphone, headphone jack and tweeters can stop working after a few minutes asleep. Sleep still reaches 1.5 W with it.
- Do not unload or reload the audio or codec drivers on a running system. Reboot instead.
- `AGENTS.md` holds the detailed working notes in shorthand, including the hibernation investigation.
- Chrome's hardware video decode, and why Meet encode stays on the CPU, is in [docs/chrome-video.md](docs/chrome-video.md).

## Files

| File | Purpose |
| --- | --- |
| `build-7.3.sh` | Builds the kernel and the NVIDIA and audio modules in `upstream/` |
| `install-7.3.sh` | Installs them beside the existing kernels (root) |
| `install-charge-limit.sh`, `proart-charge-limit`, `proart-charge-limit.service` | Restores the battery charge limit at boot and after resume |
| `p16-sleep-7.3.fragment` | Config changes on top of Ubuntu's `linux-nvidia` config |
| `patches/hid-ilitek-5554-ignore-pen-battery.patch` | Hides the touchscreen's always-empty pen battery |
| `patches/hid-asus-4b42-brightness-keys.patch` | Maps the display brightness keys (F5/F6) |
| `patches/nvidia-615.71.09-linux-7.3-dmem-cgroup.patch` | NVIDIA 615 build fix for the Linux 7.3 cgroup API |
| `patches/linux-nvidia-7.0.0-hibernate.patch`, `patches/*gb20b*` | The abandoned hibernation work on Ubuntu's 7.0 kernel and the NVIDIA driver |
| `hibernation.fragment`, `dracut/` | Config and initramfs pieces from the hibernation work |
| `CHANGES.md` | What changed and what was learned, in order |
| `docs/chrome-video.md` | Chrome VA-API decode on this GPU, and the Meet encode limit |
