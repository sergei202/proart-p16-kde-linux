# Chrome video on this machine

Tested on 2026-11-24 with Chrome 158.0.8127.36, KDE Plasma on Wayland, kernel `7.3.0-p16`, and NVIDIA 615.71.09. The panel is 3840×2400 at 120 Hz, scaled 1.75. The high CPU was Chrome's video path. KWin on the same NVIDIA OpenGL stack stayed near one core, and the GPU process had the RTX Spark open the whole time.

## Decode

Chrome on Linux only hardware-decodes through VA-API. Ubuntu's `nvidia-vaapi-driver` 0.0.14-1 installs

```
/usr/lib/aarch64-linux-gnu/dri/nvidia_drv_video.so
```

That release removed the buffer layout Chrome accepts. With it, `chrome://gpu` can list decode profiles while playback still fails: Chrome selects `VaapiVideoDecoder`, then about 50 ms later logs `video decoder fallback after initial decode error` and switches to `Dav1dVideoDecoder` (AV1) or `FFmpegVideoDecoder` (H.264). A 1440p AV1 YouTube video then sat at about two cores, all in `dav1d-worker` threads.

[nvidia-vaapi-driver 0.0.18](https://github.com/elFarto/nvidia-vaapi-driver/releases/tag/v0.0.18) (commit `982ba1c`) restores a Chromium-compatible export on the direct backend. The copy in use is built from that tag and installed at

```
/home/sergei/.local/lib/dri/nvidia_drv_video.so
```

The packaged 0.0.14 file is still in `/usr/lib`, so the driver path has to point at the local copy. `NVD_BACKEND` defaults to `direct` in 0.0.18. `nvidia_drm.modeset` is already `Y`, which this driver requires.

Chrome also refuses NVIDIA VA-API unless these features are on. They are not entries on `chrome://flags` in this build:

```
AcceleratedVideoDecodeLinuxGL,VaapiOnNvidiaGPUs,VaapiIgnoreDriverChecks
```

`VaapiOnNvidiaGPUs` is the one that matters. Without it the GPU process logs `Should skip nVidia device named: nvidia-drm` and the Video Acceleration profile list stays empty. The status line `Video Decode: Hardware accelerated` was already green before that list filled, so it does not show whether decode works. The profile list and `chrome://media-internals` do.

The menu launch is the desktop files

```
~/.local/share/applications/google-chrome.desktop
~/.local/share/applications/com.google.Chrome.desktop
```

Each `Exec=` line is `env LIBVA_DRIVERS_PATH=… LIBVA_DRIVER_NAME=nvidia NVD_BACKEND=direct` plus the three features. The same variables are in `~/.config/environment.d/nvidia-vaapi.conf` for a later login. A Chrome window that is already open keeps the old process; quit it completely before expecting a menu start to pick this up. A Chrome package update will not overwrite these desktop files, and it also will not refresh them if the upstream file gains a new action.

Checked with 0.0.18: 1080p and 1440p AV1 stay on `VaapiVideoDecoder` with `kIsPlatformVideoDecoder: true`, and Chrome sits at about a third of a core. When YouTube raised that same video to 3840×2160, the hardware decoder failed twice and the player fell back to dav1d. Cap YouTube at 1440p.

## Encode

`chrome://gpu` says `Video Encode: Software only`. Chrome's only Linux encode backend is VA-API, and 0.0.18 does not implement it. The NVENC patches ([#427](https://github.com/elFarto/nvidia-vaapi-driver/pull/427), [#438](https://github.com/elFarto/nvidia-vaapi-driver/pull/438)) are unmerged drafts and only cover H.264, HEVC, and AV1. NVIDIA's encoder does not encode VP8 or VP9, which is what Google Meet sends. Enabling **Hardware-accelerated video encode** on `chrome://flags` finds no encoder and stays on the CPU. A Vulkan encode backend for Chromium was proposed upstream in November 2026 and is not in this Chrome.

A Meet therefore still encodes the camera on the CPU. On this 20-core machine that shows up as a load of about 5–6, together with echo cancellation and compositing. Incoming video is the part that moved to NVDEC. Meet's own send-resolution control (360p or 720p) is what reduces the remaining cost.

## Leave these alone

`chrome://flags/#default-angle-vulkan` is still enabled from an earlier WebGL experiment. WebGL stayed on ANGLE OpenGL ES 3.2 (`NVIDIA RTX Spark N1X`, driver 615.71.09). The GPU log still says `'--ozone-platform=wayland' is not compatible with Vulkan` because of that flag. `Vulkan` on `chrome://gpu` stays Disabled.

Do not enable `chrome://flags/#enable-vulkan` or `#vulkan-from-angle`. Those switch the compositor onto Vulkan and tear the window. The WebGL Aquarium at 30,000 fish already holds 120 fps on the OpenGL path, so a slow WebGL page here is the page's own CPU work.
