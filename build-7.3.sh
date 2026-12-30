#!/usr/bin/env bash
# Build the Linux 7.3 P16 kernel for the ASUS ProArt P16 H7607BA (NVIDIA N1X),
# plus the NVIDIA open modules and proart_audio against it. Run as a normal user.
# Finished steps are reused on a second run. Install with install-7.3.sh.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=${WORK:-$here/upstream}
jobs=${JOBS:-$(nproc)}

kver=7.3
release=7.3.0-p16
kernel_url=https://cdn.kernel.org/pub/linux/kernel/v7.x
series_repo=https://github.com/johannhartmann/asus-proart-p16-rtx-spark-linux
series_rev=cbc574699ef274b4de3bb5dfb0761ff4d9db6847
proart_repo=https://github.com/LeonMarzollDev/proart-p16-linux
proart_rev=6d168b8edb59be8514fb94ba9ad87ca4c4cc8597
route_base_sha256=1136655fcf885059e1f6c9e2184d9e6335c84f9fd9203e9adb10431fd3d0d2fc

tree=$work/linux-$kver
series=$work/asus-proart-p16-rtx-spark-linux
extra=$work/modules-$kver
fragment=$here/p16-sleep-$kver.fragment

usage() {
	cat <<EOF
Usage: $0 [--skip-tests]

Environment:
  BASE_CONFIG  Ubuntu kernel config to start from (default: newest /boot/config-*-nvidia)
  NVIDIA_SRC   NVIDIA open module source (default: newest /usr/src/nvidia-<version>)
  AUDIO_SRC    proart-audio source (default: /usr/src/proart-audio-*, else fetched)
  WORK         work directory, about 40 GB (default: $here/upstream)
  JOBS         parallel jobs (default: nproc)
EOF
}

say() { printf '== %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

skip_tests=0
for arg; do
	case $arg in
	--skip-tests) skip_tests=1 ;;
	-h | --help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done

[ "$(uname -m)" = aarch64 ] || die "this kernel is for the ARM64 H7607BA only"
[ "$(id -u)" != 0 ] || die "run as a normal user; only install-7.3.sh needs root"

base_config=${BASE_CONFIG:-$(ls /boot/config-*-nvidia 2>/dev/null | sort -V | tail -n 1)}
[ -r "$base_config" ] || die "no Ubuntu linux-nvidia config in /boot; install linux-image-nvidia or set BASE_CONFIG"
nvidia_src=${NVIDIA_SRC:-$(ls -d /usr/src/nvidia-[0-9]* 2>/dev/null | sort -V | tail -n 1)}
[ -f "$nvidia_src/Makefile" ] || die "no NVIDIA open module source; install nvidia-kernel-source-615-open or set NVIDIA_SRC"

mkdir -p "$work"
cd "$work"

say "series $series_rev"
if [ "$(git -C "$series" rev-parse HEAD 2>/dev/null)" != "$series_rev" ]; then
	rm -rf "$series"
	git init -q "$series"
	git -C "$series" fetch -q --depth 1 "$series_repo" "$series_rev"
	git -C "$series" -c advice.detachedHead=false checkout -q FETCH_HEAD
fi

patches=()
while IFS= read -r p; do
	patches+=("$series/improvements/kernel/$p")
done <"$series/improvements/kernel/series"
route=$series/improvements/audio/route-h7607ba.patch
patches+=("$route" \
	"$here/patches/hid-ilitek-5554-ignore-pen-battery.patch" \
	"$here/patches/hid-asus-4b42-brightness-keys.patch" \
	"$here/patches/power-wrap-skip-lps0-ms-entry.patch")
recipe=$(cat "${patches[@]}" | sha256sum | cut -d' ' -f1)

if [ -d "$tree" ]; then
	[ "$(cat "$tree/.p16-patches" 2>/dev/null)" = "$recipe" ] ||
		die "$tree exists but was not patched with this recipe; move it away to start over"
	say "reusing patched $tree"
else
	for f in linux-$kver.tar.xz linux-$kver.tar.sign; do
		[ -s "$f" ] || curl -fL --retry 3 -o "$f" "$kernel_url/$f"
	done
	say "verifying linux-$kver.tar.xz against the kernel.org release keys"
	gnupg=$(mktemp -d)
	GNUPGHOME=$gnupg gpg --batch --quiet --locate-keys torvalds@kernel.org gregkh@kernel.org
	xz -cd linux-$kver.tar.xz | GNUPGHOME=$gnupg gpg --batch --verify linux-$kver.tar.sign - ||
		die "linux-$kver.tar.xz signature does not verify"
	rm -rf "$gnupg"

	rm -rf .extract
	mkdir .extract
	tar -C .extract -xf linux-$kver.tar.xz
	say "applying ${#patches[@]} patches"
	for p in "${patches[@]}"; do
		if [ "$p" = "$route" ]; then
			sum=$(sha256sum .extract/linux-$kver/sound/soc/mediatek/mt8901/mt8901-acp-sdw-legacy-mach.c | cut -d' ' -f1)
			[ "$sum" = "$route_base_sha256" ] || die "speaker routing patch base does not match"
		fi
		patch -d .extract/linux-$kver --batch --fuzz=0 -p1 -s <"$p" || die "$(basename "$p") does not apply"
	done
	echo "$recipe" >.extract/linux-$kver/.p16-patches
	mv .extract/linux-$kver "$tree"
	rmdir .extract
fi

say "config: $base_config + $(basename "$fragment")"
cp "$base_config" "$tree/.config"
(cd "$tree" && scripts/kconfig/merge_config.sh -m .config "$fragment" >/dev/null && make -s olddefconfig)
while IFS= read -r line; do
	case $line in
	CONFIG_* | "# CONFIG_"*" is not set")
		grep -qxF -- "$line" "$tree/.config" || die "config lost $line"
		;;
	esac
done <"$fragment"
make -C "$tree" -s rustavailable >/dev/null ||
	die "the Ubuntu config needs Rust: install rustc rust-src bindgen libclang-dev"

if [ "$skip_tests" = 0 ]; then
	say "series source tests"
	bash "$series/improvements/kernel/check.sh" "$tree" >"$work/check-$kver.log" 2>&1 ||
		die "series tests failed; see $work/check-$kver.log"
fi

say "building the kernel with $jobs jobs (about 20 minutes on 20 cores)"
make -C "$tree" -j"$jobs" -s
[ "$(cat "$tree/include/config/kernel.release")" = "$release" ] ||
	die "kernel release is $(cat "$tree/include/config/kernel.release"), expected $release"

rm -rf "$extra"
mkdir -p "$extra"

nv=$work/$(basename "$nvidia_src")-$kver
say "NVIDIA modules from $nvidia_src"
rm -rf "$nv"
cp -a "$nvidia_src" "$nv"
if grep -qF 'dmem_cgroup_register_region(size, name)' "$nv/nvidia/os-interface.c"; then
	patch -d "$nv" --batch --fuzz=0 -p1 -s <"$here/patches/nvidia-615.71.09-linux-7.3-dmem-cgroup.patch"
fi
make -C "$nv" -j"$jobs" SYSSRC="$tree" modules >"$work/nvidia-$kver.log" 2>&1 ||
	die "NVIDIA build failed; see $work/nvidia-$kver.log"
cp "$nv"/nvidia*.ko "$extra/"

audio_src=${AUDIO_SRC:-$(ls -d /usr/src/proart-audio-* 2>/dev/null | sort -V | tail -n 1)}
if [ -z "$audio_src" ]; then
	audio_src=$work/proart-p16-linux/drivers/proart-audio
	if [ "$(git -C "$work/proart-p16-linux" rev-parse HEAD 2>/dev/null)" != "$proart_rev" ]; then
		rm -rf "$work/proart-p16-linux"
		git init -q "$work/proart-p16-linux"
		git -C "$work/proart-p16-linux" fetch -q --depth 1 "$proart_repo" "$proart_rev"
		git -C "$work/proart-p16-linux" -c advice.detachedHead=false checkout -q FETCH_HEAD
	fi
fi
say "proart_audio from $audio_src"
audio=$work/proart-audio-$kver
rm -rf "$audio"
cp -a "$audio_src" "$audio"
make -C "$tree" M="$audio" modules >"$work/proart-audio-$kver.log" 2>&1 ||
	die "proart_audio build failed; see $work/proart-audio-$kver.log"
cp "$audio/proart_audio.ko" "$extra/"

for m in "$extra"/*.ko; do
	"$tree/scripts/sign-file" sha512 "$tree/certs/signing_key.pem" "$tree/certs/signing_key.x509" "$m"
done

say "built $release; install it with:"
echo "  pkexec \"$here/install-7.3.sh\" --default"
