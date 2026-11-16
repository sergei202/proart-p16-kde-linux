#!/bin/sh
# Install the Linux 7.3 P16 kernel that build-7.3.sh built, beside the existing kernels.
# Run as root with an absolute path, for example: pkexec "$PWD/install-7.3.sh" --default
# --default also makes it the saved GRUB default. Without it, pick it under Advanced options.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
tree=$here/upstream/linux-7.3
extra=$here/upstream/modules-7.3
rel=$(cat "$tree/include/config/kernel.release")
mods=/lib/modules/$rel

set_default=0
case ${1-} in
--default) set_default=1 ;;
"") ;;
*) echo "usage: $0 [--default]" >&2; exit 2 ;;
esac

[ "$(id -u)" = 0 ] || { echo "run as root, for example with pkexec" >&2; exit 1; }
ls "$extra"/nvidia.ko "$extra"/proart_audio.ko >/dev/null

make -C "$tree" -s modules_install INSTALL_MOD_STRIP=1
ln -sfn "$tree" "$mods/build"
ln -sfn "$tree" "$mods/source"

install -d "$mods/updates/dkms"
install -m 644 "$extra"/*.ko "$mods/updates/dkms/"
depmod -a "$rel"

install -m 644 "$tree/arch/arm64/boot/vmlinuz.efi" "/boot/vmlinuz-$rel"
install -m 644 "$tree/System.map" "/boot/System.map-$rel"
install -m 644 "$tree/.config" "/boot/config-$rel"

# flash-kernel's hook exits 1 for a non-deb kernel after the initrd is written.
update-initramfs -c -k "$rel" || true
test -s "/boot/initrd.img-$rel"
update-grub

grep -q 'Windows 2022' /etc/default/grub ||
	echo "warning: GRUB_CMDLINE_LINUX_DEFAULT lacks acpi_osi=\"!Windows 2022\"" >&2

if [ "$set_default" = 1 ]; then
	menu=$(grep -o -m 1 "gnulinux-advanced-[0-9a-f-]*" /boot/grub/grub.cfg)
	entry=$(grep -o -m 1 "gnulinux-$rel-advanced-[0-9a-f-]*" /boot/grub/grub.cfg)
	grub-set-default "$menu>$entry"
	grep -q '^GRUB_DEFAULT=saved' /etc/default/grub ||
		echo "warning: GRUB_DEFAULT is not 'saved', so the saved default is ignored" >&2
	echo "GRUB default: $menu>$entry"
fi

echo "installed $rel"
