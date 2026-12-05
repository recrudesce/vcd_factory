# CD-i VCD Factory (`vcd_factory.ps1`)

A Windows PowerShell batch script that converts video files into **CD-i-compatible Video CD (VCD 2.0)** disc images (`.bin`/`.cue`, plus optional `.chd` compression).

It automatically detects source framerates, center-crops to 4:3, encodes compliant MPEG-1 video and MP2 audio, multiplexes with `mplex`, authors a CD-RTOS CD-BRIDGE VCD 2.0 image with `vcdxbuild`, and downloads missing encoding tools on first run.

Essentially a Powershell implementation of https://github.com/mrchrisster/mister_cdi_vcd_creator/ by the wonderful [@mrchrisster](https://github.com/mrchrisster) plus some personal reading I did into ffmpeg's inability to do I frames properly helped by the CDI Community Discord.
---

## Features

- **Automatic Dependency Setup**: Checks `PATH` and `.\tools\` for required utilities and downloads missing ones automatically (`ffmpeg`/`ffprobe`, `mjpegtools`, `VCDImager`, and `cdrtfe` for its `cygwin*.dll` runtime).
- **Automatic or Forced TV Standard**: Auto-detects PAL (`352×288 @ 25 fps`), NTSC FILM (`352×240 @ 23.976 fps`), or NTSC VIDEO (`352×240 @ 29.97 fps`), or forces **PAL** (`-ForcePal`) / **NTSC** (`-ForceNtsc`) regardless of source framerate—with optional 24→25 fps `-PalSpeedup` and 25→23.976 fps `-NtscSlowdown`.
- **4:3 Center-Cropping & Filtering**: Crops widescreen sources to 4:3, scales with bicubic filtering, and applies light denoising (`hqdn3d`) and EBU R128 loudness normalization (`loudnorm`) by default.
- **CD-i Bridge Support**: Supports either a local `MISTRVCD.APP` (default) or the classic Philips `CDI_VCD.APP` bridge (`-UseCdiVcd`, downloaded and configured automatically).
- **Optional CHD Output**: Automatically compresses `.cue`/`.bin` images to `.chd` if `chdman` is available on `PATH`.
- **Per-Video UTF-8 Logs**: Captures full stdout and stderr from encoding, multiplexing, authoring, and CHD compression into `.\output\<name>.log` using UTF-8 encoding.

---

## Requirements

- **OS**: Windows with PowerShell (`powershell.exe` / Windows PowerShell 5.1+).
- **CD-i Player App**:
  - **Default mode**: Place `MISTRVCD.APP` in the same directory as `vcd_factory.ps1`.
  - **Philips Bridge mode**: Pass `-UseCdiVcd` to automatically download and use `CDI_VCD.APP` (no manual file needed).
- **Optional**:
  - **7-Zip** (or a `tar` build with `.7z` support) if `ffmpeg`/`ffprobe` are not already on `PATH` and need to be auto-extracted.
  - **`chdman`** (from MAME) on `PATH` for automatic `.chd` creation.

### Tools Managed Automatically

If not found on `PATH`, the script downloads and extracts these into `.\tools\`:

| Tool | Binaries Used | Purpose |
| :--- | :--- | :--- |
| **FFmpeg** | `ffmpeg`, `ffprobe` | Probing, filtering, decoding, and MP2 audio encoding |
| **mjpegtools** | `mpeg2enc`, `mplex` | MPEG-1 VCD video encoding and strict VCD multiplexing |
| **VCDImager** | `vcdxbuild` | Authoring VCD 2.0 `.bin`/`.cue` disc images |
| **cdrtfe** | `cygwin*.dll` | Always overwrites VCDImager's older bundled `cygwin*.dll` to prevent crashes on modern Windows |

---

## Quick Start

1. Place your source video files into the `.\input\` folder (created automatically on first run if missing).
2. If not using `-UseCdiVcd`, place `MISTRVCD.APP` next to `vcd_factory.ps1`.
3. Run the script from PowerShell in the project root:

```powershell
.\vcd_factory.ps1
```

If PowerShell blocks script execution, run:

```powershell
powershell -ExecutionPolicy Bypass -File .\vcd_factory.ps1
```

Finished images and logs will appear in `.\output\`.

---

## Usage & Options

```powershell
.\vcd_factory.ps1 [-Fast] [-FastAudio] [-Lax] [-ForceMono] [-UseCdiVcd] [-ForcePal] [-ForceNtsc] [-PalSpeedup] [-NtscSlowdown]
```

| Switch | Description |
| :--- | :--- |
| `-Fast` | Faster video encoding: skips `hqdn3d` denoising, lowers quality target (`-q 8` vs `-q 6`), uses GOP size 15 instead of closed GOP 12, and speeds up motion search. |
| `-FastAudio` | Skips EBU R128 loudness normalization (`loudnorm=I=-16:TP=-1.5:LRA=11`). |
| `-Lax` | In addition to the strict VCD multiplex (`mplex -f 1 -R11`), builds a second `<name>_lax.bin`/`.cue` (and `.chd`) without `-R11`. |
| `-ForceMono` | Encodes MP2 audio as **mono @ 128 kbps** instead of **stereo @ 224 kbps** (44.1 kHz in both cases). |
| `-UseCdiVcd` | Uses the Philips CD-i VCD bridge (`CDI_VCD.APP` + `CDI_VCD.CFG`, auto-downloaded to `.\cdi_fix\`) instead of `.\MISTRVCD.APP`. |
| `-ForcePal` | Forces **PAL (`352×288 @ 25 fps`)** output for every video regardless of input framerate. Keeps original runtime/audio speed via `-r 25` (combine with `-PalSpeedup` for smooth 24→25 fps speedup on film sources). |
| `-ForceNtsc` | Forces **NTSC (`352×240`)** output for every video regardless of input framerate (`23.976 fps` for `< 25 fps` sources, `29.97 fps` for `25`/`50`/`≥ 26 fps` sources; combine with `-NtscSlowdown` for smooth 25→23.976 fps slowdown on 25 fps sources). |
| `-PalSpeedup` | Converts 23.976/24 fps sources to **PAL 25 fps (`352×288`)** using `setpts=24/25*PTS` and `atempo=1.0416667`. |
| `-NtscSlowdown` | Converts 25 fps PAL sources to **NTSC FILM 23.976 fps (`352×240`)** using `setpts=25025/24000*PTS` and `atempo=0.959041`. |

> **Note:** PAL flags (`-ForcePal`, `-PalSpeedup`) and NTSC flags (`-ForceNtsc`, `-NtscSlowdown`) are mutually exclusive.

### Examples

```powershell
# Standard quality batch conversion using the Philips CD-i bridge
.\vcd_factory.ps1 -UseCdiVcd

# Force PAL output for all videos (with smooth 24->25 fps speedup on film sources)
.\vcd_factory.ps1 -UseCdiVcd -ForcePal -PalSpeedup

# Force NTSC output for all videos (with smooth 25->23.976 fps slowdown on 25 fps sources)
.\vcd_factory.ps1 -UseCdiVcd -ForceNtsc -NtscSlowdown

# Fast encode with mono audio and both strict + lax disc images using MISTRVCD.APP
.\vcd_factory.ps1 -Fast -FastAudio -ForceMono -Lax
```

---

## Encoding Behavior

### Framerate & Resolution Mapping

The script probes the primary video stream (`r_frame_rate`) and rounds to the nearest integer:

| Detected FPS | Flag | Output Standard | Framerate | Resolution |
| :--- | :--- | :--- | :--- | :--- |
| *(any)* | `-ForcePal` | PAL *(Forced)* | `25 fps` | `352×288` |
| `23`–`24` | `-ForcePal -PalSpeedup` (or `-PalSpeedup`) | PAL Speedup | `25 fps` (`24→25`) | `352×288` |
| `25` or `50` | *(default)* | PAL | `25 fps` | `352×288` |
| `25` | `-ForceNtsc -NtscSlowdown` (or `-NtscSlowdown`) | NTSC Slowdown | `23.976 fps` (`25→23.976`) | `352×240` |
| `25` or `50` | `-ForceNtsc` | NTSC VIDEO *(Forced)* | `29.97 fps` | `352×240` |
| `< 25` | *(default or `-ForceNtsc`)* | NTSC FILM | `23.976 fps` | `352×240` |
| `≥ 26` (non-50) | *(default or `-ForceNtsc`)* | NTSC VIDEO | `29.97 fps` | `352×240` |

### Video & Audio Pipeline

- **Video**: `ffmpeg` filters (`hqdn3d` → 4:3 center crop → bicubic scale → `yuv420p`) piped directly via `cmd.exe` as `yuv4mpegpipe` into `mpeg2enc` (`-f 2 -b 1100 -V 40 -K tmpgenc -a 2`).
- **Audio**: `ffmpeg` encodes to MPEG-1 Layer II (`mp2`), `44100 Hz`, stereo `224 kbps` (or mono `128 kbps` with `-ForceMono`), with `loudnorm` enabled unless `-FastAudio` is set.
- **Multiplexing & Authoring**: `mplex -f 1 -R11` creates `compliant.mpg`, which `vcdxbuild` authors into a VCD 2.0 CD-RTOS CD-BRIDGE image.

---

## Directory Structure

```text
vcd_maker/
├── vcd_factory.ps1   # Main batch conversion script
├── MISTRVCD.APP      # (Optional) User-supplied CD-i player app for default mode
├── input/            # Place source video files here
├── output/           # Generated .bin, .cue, optional .chd, and .log files
├── tools/            # Auto-downloaded tools (ffmpeg, mjpegtools, vcdimager, cdrtfe)
└── cdi_fix/          # Auto-downloaded Philips CD-i bridge files (-UseCdiVcd)
```

> **Note:** Files in `.\input\` with extensions `.chd`, `.bin`, `.cue`, `.iso`, or `.log` (or files without a video stream) are automatically skipped. Output filenames are sanitized (spaces replaced with `_`, special characters stripped) for CD-RTOS Volume ID compatibility.

---

## Troubleshooting

- **Automated tool download blocked**: If VideoHelp blocks `Invoke-WebRequest`, download the archive mentioned in the console output in your browser and extract it manually into the corresponding subfolder under `.\tools\`, then re-run.
- **`vcdxbuild` fails or crashes (e.g., `.stackdump`)**: VCDImager bundles an outdated `cygwin1.dll` that can crash on modern Windows. The script automatically overwrites it with the newer `cygwin*.dll` from `.\tools\cdrtfe\` on each run—if you installed VCDImager elsewhere on `PATH`, replace its `cygwin1.dll` manually and inspect `.\output\<name>.log` for details.
- **Missing `MISTRVCD.APP`**: Either place `MISTRVCD.APP` in the project root or re-run with `-UseCdiVcd`.
- **No `.chd` files created**: Install MAME's `chdman` and ensure it is on your system `PATH`.
