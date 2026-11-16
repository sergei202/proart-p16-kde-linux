#!/bin/sh
# Install the Linux 7.3 P16 sleep kernel beside the existing kernels.
# Run as root (pkexec). Does not change the GRUB default.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
tree=$here/upstream/linux-7.3
rel=$(cat "$tree/include/config/kernel.release")
mods=/lib/modules/$rel

make -C "$tree" -s modules_install INSTALL_MOD_STRIP=1
ln -sfn "$tree" "$mods/build"
ln -sfn "$tree" "$mods/source"

install -d "$mods/updates/dkms"
install -m 644 "$here"/nvidia-615.71.09-7.3/nvidia*.ko \
    "$here"/proart-audio-7.3/proart_audio.ko "$mods/updates/dkms/"
depmod -a "$rel"

install -m 644 "$tree/arch/arm64/boot/vmlinuz.efi" "/boot/vmlinuz-$rel"
install -m 644 "$tree/System.map" "/boot/System.map-$rel"
install -m 644 "$tree/.config" "/boot/config-$rel"

# flash-kernel's hook exits 1 for a non-deb kernel after the initrd is written.
update-initramfs -c -k "$rel" || true
test -s "/boot/initrd.img-$rel"
update-grub

echo "installed $rel"
