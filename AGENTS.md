# Agent notes

## Hibernation

Goal: hibernate and resume this machine. Sleep is not the goal. The ProArt install forces s2idle because PSCI `deep` never wakes, and s2idle drains the battery (about 11 W; `proart_battery` Modern Standby notifies `0xb7` / `0x9a` / `0xae` exist but ship with `standby_notify=0`).

Do not run `systemctl hibernate`, write `/sys/power/state`, or reboot. The user does that. A failed attempt hard-locks the machine and they have to hold the power button. `sudo` needs a password. `pkexec` works and raises a KDE dialog.

### Machine

- ASUS ProArt P16 H7607BA, BIOS H7607BA.303, hostname `proart`. KDE on Ubuntu 26.04.1 (resolute), systemd 259.9. aarch64. Secure Boot is off.
- SoC is NVIDIA N1X (GB20B). GPU `000f:01:00.0`, `10de:2e03`, "RTX Spark N1X" (6144-core Blackwell). CPU is 10x Cortex-X925 + 10x Cortex-A725. About 113 GiB RAM.
- `/proc/driver/nvidia/gpus/000f:01:00.0/power`: video memory active; self-refresh not supported; video memory off not supported; Tegra iGPU rail-gating disabled; S0ix platform supported, driver status disabled. Runtime D3 disabled. `EnableGpuFirmware` is 18 (GSP on). `NVreg_EnableGpuFirmware=0` is not a useful experiment on this Blackwell part.
- `10de:2e03` is not in `pci_devid_is_self_hosted()` (`nvidia/detect-self-hosted.h`). `nv->is_tegra_pci_igpu` is only assigned inside the closed `nv-kernel.o` blob, not in the open sources. `nv_dev_needs_vidmem_preservation()` is false for a Tegra PCI iGPU or SoC display device (`common/inc/nv.h`).

### Disk and resume

Root is ext4, not encrypted. Two NVMe disks. Linux root is GPT `PARTUUID=704bc192-280c-4e0a-ad0a-6c0c8bf89da2`, filesystem UUID `0ab474b7-ef50-40fb-82bc-f48134cbd9d5`. EFI on the Linux disk is `EE16-00FA`. The other disk is Windows. NVMe enumeration order changes across kernels and boots: Linux has come up as both `nvme0` and `nvme1`.

Swap is `/swapfile`, 128 GiB (`137438953472` bytes), priority -1, on the Linux root ext4. Many extents are unwritten (`fallocate`). The first extent's physical offset is `258560000` (4 KiB pages). That offset is partition-relative and stayed correct after the NVMe renumber. Check it with `filefrag -v /swapfile` before trusting it again.

`/etc/default/grub` `GRUB_CMDLINE_LINUX_DEFAULT` is:

```
quiet splash console=tty0 acpi_osi="!Windows 2022" resume=PARTUUID=704bc192-280c-4e0a-ad0a-6c0c8bf89da2 resume_offset=258560000
```

`GRUB_DEFAULT=saved`, timeout 5, menu visible. The saved entry is the hibernate kernel's advanced-menu id. The PARTUUID is on the hibernate, stock nvidia, and generic entries. A running kernel does not pick up a new `resume=` until the next boot. Do not hibernate on a boot that still has the old device.

`resume=` must be something `early_lookup_bdev()` (`block/early-lookup.c`) accepts: `PARTUUID=`, `PARTLABEL=`, `/dev/name`, or major:minor. It does not accept a filesystem `UUID=`. After the PARTUUID fix, `/sys/power/resume` is `259:2` (the Linux partition) and `/sys/power/resume_offset` is `258560000`. `PM: Image not found (code -22)` on a boot with no image is normal.

The first hibernate attempt failed in userspace before any of this GPU work: `resume=/dev/nvme0n1p2` resolved to `259:5`, the Windows 16 MB MSR, because the disks had swapped names. `systemd-hibernate-resume` logged `Unable to resume from device '/dev/nvme0n1p2' (259:5)`. `systemctl hibernate` failed with `Specified resume device is missing or is not an active swap device`. The KDE login hibernate button was grayed out for the same reason. systemd 259 (`hibernation_is_safe()` / `find_suitable_hibernation_device_full()`) requires `/sys/power/resume` to be the swapfile's backing device and, for a swapfile, `/sys/power/resume_offset` to match the file's extent. A wrong `resume=` returns `ESTALE` and does not fall back to another swap. EFI `HibernateLocation` was not populated.

Initramfs is dracut 110 (`update-initramfs` invokes it). Resume is the kernel command line plus `systemd-hibernate-resume`, not `scripts/local-premount/resume`. The stock initrd does not contain that script. initramfs-tools `hooks/resume` only autodetects `/dev/*` lines in `/proc/swaps`, so a swapfile is skipped. `flash-kernel`'s post-update hook exits 1 (`dpkg-query: no packages found matching`) for this non-deb kernel. The initrd is already written by then. GRUB boots `/boot/vmlinuz-*` directly, so the hook is harmless. Re-run `update-grub` if that failure aborted it.

`/sys/power/state` on the hibernate kernel is `freeze mem disk`. `/sys/power/disk` defaults to `[shutdown]`. `/etc/systemd/sleep.conf.d/50-proart-s2idle.conf` sets `MemorySleepMode=s2idle` only. That does not disable hibernate.

### Kernel

Stock `7.0.0-1025-nvidia` (`linux-image-7.0.0-1025-nvidia` 7.0.0-1025.26, source `linux-nvidia`) and `7.0.0-43-generic` both have `# CONFIG_HIBERNATION is not set`. `CONFIG_ARCH_HIBERNATION_POSSIBLE=y`. The annotation in `debian.master/config/annotations` forces arm64 and ppc64el off, citing LP #1867753, which is a 20.04 request to unset `HIBERNATION`, not evidence that arm64 hibernation is broken. Keep the stock kernel installed and bootable.

The custom kernel is built from `upstream/linux-nvidia-7.0.0` (Ubuntu `linux-nvidia` 7.0.0-1025.26, Makefile `7.0.14`). Do not build with `debian/rules`; that would replace `uname` `7.0.0-1025-nvidia` and the 64k flavour. `hibernation.fragment` is merged onto a copy of `/boot/config-7.0.0-1025-nvidia` with `scripts/kconfig/merge_config.sh -n -m`, then `olddefconfig`. It sets `CONFIG_HIBERNATION`, snapshot dev, LZ4 as the only hibernation compressor, and `CONFIG_LOCALVERSION="-1025-nvidia-hibernate"`. `uname` is `7.0.14-1025-nvidia-hibernate`. Ubuntu's packaging, not `LOCALVERSION`, is what makes the stock uname `7.0.0-1025-nvidia`. Image is the EFI zboot `arch/arm64/boot/vmlinuz.efi`. `CONFIG_MODULE_SIG=y`, `CONFIG_MODULE_SIG_ALL=y`, `CONFIG_MODULE_SIG_FORCE` unset.

`/lib/modules/7.0.14-1025-nvidia-hibernate/{build,source}` symlink to `upstream/linux-nvidia-7.0.0`. Leave that tree in place; DKMS needs it. Installed kernel modules were stripped (`INSTALL_MOD_STRIP=1`). `debian/scripts/sign-module` shipped mode `644`. If it is not executable, `modules_install` prints `Permission denied` and skips signing while still returning 0. `aes_ce_blk` stayed unsigned from the install where signing started too late and taints the kernel (`module verification failed`).

`kdump-tools` spends about two minutes building its initrd on first boot of this kernel, then fails to parse the command line because `acpi_osi="!Windows 2022"` splits. `plymouth-read-write.service` also stalls. There is no journal line that says to press Enter. `dracut-cmdline-ask` only prompts for `rd.cmdline=ask`.

`grep -i hibernate` does not match `CONFIG_HIBERNATION`.

### NVIDIA driver

Open modules 615.71.09, package `nvidia-kernel-source-615-open`, source copy in `nvidia-615.71.09/` (the `/usr/src` tree is not writable). Rebuild against this kernel with `make SYSSRC=/lib/modules/$(uname -r)/build modules`, install with `INSTALL_MOD_DIR=updates/dkms` so the framebuffer initrd hook picks them up, and sign with the kernel's `modules_install` path (`Build time autogenerated kernel key`). Then `update-initramfs -u -k 7.0.14-1025-nvidia-hibernate`. The module in memory does not change until reboot.

ProArt DKMS already built for this kernel: `hid-asus-proart` 1.2, `proart-audio` 1.0, `proart-battery` 1.8, signed with `/usr/bin/kmodsign` and the MOK in `/var/lib/shim-signed/mok/`. In-tree `hid-asus.ko` is archived out of the way.

Modprobe config that matters:

- `/etc/modprobe.d/nvidia-graphics-drivers-kms.conf`: `NVreg_PreserveVideoMemoryAllocations=1`, `NVreg_TemporaryFilePath=/var`
- `/etc/modprobe.d/proart-nvidia-battery-cap.conf`: `NVreg_RegistryDwords=RMSkipACPIBattCap=1`
- `NVreg_DynamicPowerManagement=3`, `nvidia_drm modeset=1`
- `UseKernelSuspendNotifiers` is 1

`/usr/lib/systemd/system/nvidia-hibernate.service` runs `nvidia-sleep.sh hibernate` before `systemd-hibernate.service`. The script does `chvt 63` and `echo hibernate > /proc/driver/nvidia/suspend`. That write calls `nv_set_system_power_state(NV_POWER_STATE_IN_HIBERNATE)`. On every attempt the unit finished in the same second, so that call returned. It did not produce the multi-hour lock. `/usr/lib/systemd/system-sleep/nvidia` only writes `hibernate` for suspend-then-hibernate, not for a normal hibernate. Its `post` path calls `nvidia-sleep.sh resume`.

Driver PM, in `nvidia/nv.c`:

- `nv_pm_notifier` runs on `PM_HIBERNATION_PREPARE`, which `hibernate()` calls after printing `PM: hibernation: hibernation entry` and after `pm_prepare_console()`. User processes are not frozen yet.
- `nv_suspend_devices()` always calls `nvidia_modeset_suspend()`. It calls `nvidia_suspend(..., is_procfs=NV_TRUE)` only when `nv_dev_needs_vidmem_preservation()` is true. It still sets `nv_system_power_state`.
- If the power state is already `NV_POWER_STATE_IN_HIBERNATE`, `nv_set_system_power_state()` returns without touching RM.
- `nv_pmops_freeze` is the PCI `.freeze` callback, inside `hibernation_snapshot()`, after `freeze_processes()`. `nv_pmops_thaw` and `nv_pmops_poweroff` return 0. `nv_pmops_restore` calls `nvidia_resume()`.
- `nvidia_suspend()` with `NV_FLAG_SUSPENDED` already set only bumps `suspend_count`. The preserve-vidmem guard refuses a kernel suspend (`NV_ERR_NOT_SUPPORTED`) when preservation is required and the caller is not procfs. `nv_pmops_freeze` used to answer that failure by calling `nvidia_resume()`.
- GSP, RM resource free, and `_kgspCheckAndLogTimeout` live in `nvidia/nv-kernel.o`, not in the open `.c` files.

`pci_pm_freeze_noirq()` still saves PCI config if the driver did not. `pci_pm_poweroff()` clears `state_saved`, and `pci_pm_poweroff_noirq()` then calls `pci_prepare_to_sleep()` for a device with no subordinate. That D3 transition is after the image is written. No attempt has gotten that far.

### What the lock actually is

`hibernate()` logs `hibernation entry`, then suspends the console. The screen is black from that moment even when the machine is still working. Printks after `freeze_processes()` do not reach the journal, because journald is frozen. Printks from the notifier can, because it runs first.

Confirmed failure, 2026-11-13 21:58, `sudo systemctl hibernate` on `7.0.14-1025-nvidia-hibernate`: the service finished, systemd logged the sleep operation, the kernel logged `hibernation entry`, and the next records were the following morning. `systemd-sleep` was inside `[nvidia]` (`_nv04AllocWithAccess`, `_kgspCheckAndLogTimeout`, `serverFreeResourceRpcUnderLock`, `rmclientFreeResource_IMPL`). `arm-smmu-v3.2.auto` reported `unexpected global error` and `CMDQ error (cons 0x0100001b): Illegal command` with command word `0x000000000fc02046`. The journal dropped about 44 million kernel messages. That word is a `CMD_SYNC` (opcode `0x46`, CS=SEV, MSH=ISH, MSIATTR=OIWB), the command `arm_smmu_cmdq_build_cmd()` writes. `arm_smmu_gerror_handler()` tries to replace the offending command with another `CMD_SYNC` and the error does not clear, so the IRQ keeps firing. `cons` stayed `0x0100001b`. No hibernation image was written.

s2idle still returns. One cycle on 2026-11-14 stayed down from 10:10 to 11:02 and woke. `nv_pmops_suspend()` uses `NV_PM_ACTION_STANDBY`. That path is not what locks the machine.

A second `systemctl hibernate` the same morning (09:20) was the same entry-then-nothing pattern. Treat "I tried twice" as real even when one of the boots also contains an s2idle cycle.

### Patches tried

1. `nv_pmops_freeze` called `nvidia_suspend(NV_PM_ACTION_STANDBY)` instead of `HIBERNATE`, on the theory that s2idle's transition was safe. Installed, booted, tried at 14:12 and 14:18 on 2026-11-14. Both logged `hibernation entry` and the following boot logged `PM: Image not found`. The string `hibernate freeze using standby transition` never appeared. That is expected if the hang is the notifier (before this function, and the printk never happened) or device freeze (after journald is frozen). This did not fix it. The change has been replaced.

2. Current tree, installed to `/lib/modules/7.0.14-1025-nvidia-hibernate/updates/dkms/nvidia.ko` and the initrd at 14:52, not yet booted or tested. `PM_HIBERNATION_PREPARE` and `PM_POST_HIBERNATION` return `NOTIFY_OK` without `nv_set_system_power_state()`. `nv_pmops_freeze` returns 0 without `nvidia_suspend()`. Log strings: `NVRM: skipping GPU hibernate notifier` and `NVRM: skipping GPU freeze during hibernation`. s2idle still uses `nv_pmops_suspend()` → `STANDBY`. The userspace procfs write still happens and has always returned immediately. Reboot before judging this build. The module currently in memory is the previous one until then.

If this boot gets past `hibernation entry`, the notifier line should show up in the journal within a second or two, because journald is still running. Absence of that line means this module was not loaded. The freeze line will not show up until the image resumes or the attempt aborts, because processes are frozen by then. A working attempt powers off by itself after several minutes of a black screen. Ten minutes with no power-off is another lock.

Resume is unsolved even if the snapshot works. Nothing in this patch re-inits the GSP after the power cut. `nv_pmops_restore` still calls `nvidia_resume()`, which returns immediately unless `NV_FLAG_SUSPENDED` was set. A restored session can come back with a dead GPU. `rm_init_adapter()` / `rm_shutdown_adapter()` exist, but calling them under a live KWin DRM device is not a small change.

### Sharing the work later

After one real resume, the GitHub side is an optional script plus test notes on [proart-p16-linux](https://github.com/LeonMarzollDev/proart-p16-linux), not a kernel binary. Default install stays on s2idle. GPL-2.0. The local clone at `/home/sergei/tmp/proart-p16-linux` is from Nov 12 and is behind. The durable fix is a Launchpad bug on source package `linux-nvidia` asking for `CONFIG_HIBERNATION`. Notes worth attaching: BIOS H7607BA.303, this kernel, NVIDIA 615.71.09, KDE, whether resume actually restored the session, GPU, keyboard, audio, and battery across the power-off.

## Git

This directory is a git repo with no remote. Do not `git add` `upstream/` (about 34 GiB of kernel source and build output) or `nvidia-615.71.09/` (the module tree plus objects). Both are gitignored, along with `*.log`.

Track the recipe, not the trees. The GB20B driver edit is `patches/nvidia-615.71.09-gb20b-hibernate.patch`, taken against `/usr/src/nvidia-615.71.09`. Reapply it from the module source root with `patch -p1`. `conftest/` and `nv_compiler.h` in the module tree are generated by the build. After editing `nvidia-615.71.09/nvidia/nv.c`, regenerate that patch before committing.
