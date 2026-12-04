param(
    [switch]$Fast,
    [switch]$FastAudio,
    [switch]$Lax,
    [switch]$ForceMono,
    [switch]$UseCdiVcd,
    [switch]$ForcePal,
    [switch]$ForceNtsc,
    [switch]$PalSpeedup,
    [switch]$NtscSlowdown
)

$ErrorActionPreference = "Continue"

# --- CONFIGURATION ---
$InputDir  = ".\input"
$OutputDir = ".\output"
$CdiFixDir = ".\cdi_fix"
$MistrApp  = ".\MISTRVCD.APP"
$ToolsDir  = ".\tools"

# --- 1. SYSTEM CHECK & AUTO-DOWNLOAD ---
function Add-ToolSubdirsToPath {
    if (Test-Path $ToolsDir) {
        $exeDirs = Get-ChildItem -Path $ToolsDir -Filter "*.exe" -Recurse |
                   Select-Object -ExpandProperty DirectoryName -Unique
        foreach ($dir in $exeDirs) {
            if ($env:PATH -notlike "*$dir*") {
                $env:PATH = "$dir;$env:PATH"
            }
        }
    }
}

function Download-And-Extract {
    param([string]$Url, [string]$DestFolder, [string]$Label)

    if (-not (Test-Path $ToolsDir)) { New-Item -ItemType Directory -Path $ToolsDir | Out-Null }
    $ext = [System.IO.Path]::GetExtension($Url).ToLower()
    $archivePath = Join-Path $ToolsDir "$Label$ext"
    $extractPath = Join-Path $ToolsDir $DestFolder

    Write-Host "Downloading $Label..." -ForegroundColor Cyan
    try {
        $headers = @{
            "Referer"    = "https://www.videohelp.com/"
            "User-Agent" = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"
        }
        Invoke-WebRequest -Uri $Url -OutFile $archivePath -Headers $headers -UseBasicParsing

        if (-not (Test-Path $extractPath)) { New-Item -ItemType Directory -Path $extractPath | Out-Null }

        if ($ext -eq ".zip") {
            Expand-Archive -Path $archivePath -DestinationPath $extractPath -Force
        } elseif ($ext -eq ".7z") {
            $sevenZip = Get-Command "7z" -ErrorAction SilentlyContinue
            if (-not $sevenZip -and (Test-Path "C:\Program Files\7-Zip\7z.exe")) {
                $sevenZip = "C:\Program Files\7-Zip\7z.exe"
            }

            if ($sevenZip) {
                & $sevenZip x $archivePath "-o$extractPath" -y | Out-Null
            } elseif (Get-Command "tar" -ErrorAction SilentlyContinue) {
                & tar -xf $archivePath -C $extractPath
            } else {
                throw "No .7z extractor found. Install 7-Zip or extract $archivePath manually into $extractPath."
            }

            if ($LASTEXITCODE -ne 0) {
                throw "Extraction of $archivePath failed (exit code $LASTEXITCODE). Install 7-Zip or extract it manually into $extractPath."
            }
        }

        Remove-Item $archivePath -Force
        Write-Host "  Extracted $Label to $extractPath" -ForegroundColor Green
    } catch {
        Write-Host "ERROR: Failed to download or extract $Label from $Url" -ForegroundColor Red
        Write-Host "  $($_.Exception.Message)" -ForegroundColor Yellow
        Write-Host "  If VideoHelp blocked the automated request, download it in your browser and extract it into $extractPath" -ForegroundColor Yellow
        if (Test-Path $archivePath) { Remove-Item $archivePath -Force }
    }
}

function Check-Dependencies {
    Write-Host "Checking system dependencies..." -ForegroundColor Cyan

    # Load any previously downloaded tools first
    Add-ToolSubdirsToPath

    # Auto-download ffmpeg if ffmpeg or ffprobe is missing
    if (-not (Get-Command "ffmpeg" -ErrorAction SilentlyContinue) -or
        -not (Get-Command "ffprobe" -ErrorAction SilentlyContinue)) {
        Download-And-Extract `
            -Url "https://www.videohelp.com/download/ffmpeg-9.1-full_build.7z" `
            -DestFolder "ffmpeg" `
            -Label "ffmpeg"
        Add-ToolSubdirsToPath
    }

    # Auto-download mjpegtools if mpeg2enc or mplex is missing
    if (-not (Get-Command "mpeg2enc" -ErrorAction SilentlyContinue) -or
        -not (Get-Command "mplex" -ErrorAction SilentlyContinue)) {
        Download-And-Extract `
            -Url "https://www.videohelp.com/download/mjpegtools-2.1.0-mingw-bin64.zip" `
            -DestFolder "mjpegtools" `
            -Label "mjpegtools"
        Add-ToolSubdirsToPath
    }

    # Auto-download cdrtfe (needed for Cygwin DLL)
    $cdrtfeDir = Join-Path $ToolsDir "cdrtfe"
    if (-not (Test-Path $cdrtfeDir)) {
        Download-And-Extract `
            -Url "https://www.videohelp.com/download/cdrtfe-1.5.9.1.zip" `
            -DestFolder "cdrtfe" `
            -Label "cdrtfe"
        Add-ToolSubdirsToPath
    }

    # Auto-download VCDImager if vcdxbuild is missing
    if (-not (Get-Command "vcdxbuild" -ErrorAction SilentlyContinue)) {
        Download-And-Extract `
            -Url "https://www.videohelp.com/download/VCDImager0712.zip" `
            -DestFolder "vcdimager" `
            -Label "vcdimager"
        Add-ToolSubdirsToPath
    }

    # Always overwrite VCDImager's bundled cygwin*.dll with the newer one from cdrtfe
    $vcdxExe = Get-ChildItem -Path (Join-Path $ToolsDir "vcdimager") -Filter "vcdxbuild.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($vcdxExe) {
        $vcdDir = $vcdxExe.DirectoryName
        $cygwinSource = Join-Path $ToolsDir "cdrtfe\cdrtfe-1.5.9.1\tools\cygwin"
        $cygwinDlls = Get-ChildItem -Path $cygwinSource -Filter "cygwin*.dll" -ErrorAction SilentlyContinue

        if (-not $cygwinDlls) {
            $cygwinDlls = Get-ChildItem -Path $cdrtfeDir -Filter "cygwin*.dll" -Recurse -ErrorAction SilentlyContinue
        }

        foreach ($dll in $cygwinDlls) {
            $destDll = Join-Path $vcdDir $dll.Name
            Copy-Item -Path $dll.FullName -Destination $destDll -Force
            Write-Host "  Overwrote $($dll.Name) in $vcdDir" -ForegroundColor Green
        }
    }

    # Final verification
    $required = @("ffmpeg", "ffprobe", "mpeg2enc", "mplex", "vcdxbuild")
    $missing = @()
    foreach ($tool in $required) {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            $missing += $tool
        }
    }

    if ($missing.Count -gt 0) {
        Write-Host "ERROR: Still missing required tools: $($missing -join ', ')" -ForegroundColor Red
        Write-Host "Extract the missing tools manually into .\tools\ and re-run." -ForegroundColor Yellow
        exit 1
    }

    if (-not (Get-Command "chdman" -ErrorAction SilentlyContinue)) {
        Write-Host "NOTE: chdman not found in PATH. Skipping .chd compression." -ForegroundColor Yellow
    } else {
        Write-Host "All tools found." -ForegroundColor Green
    }
}

# --- 2. BRIDGE & CONFIG SETUP ---
function Setup-Bridge {
    if (-not (Test-Path $CdiFixDir)) { New-Item -ItemType Directory -Path $CdiFixDir | Out-Null }

    $cdiAppPath = Join-Path $CdiFixDir "CDI_VCD.APP"
    if (-not (Test-Path $cdiAppPath)) {
        Write-Host "Downloading CD-i VCD bridge..." -ForegroundColor Cyan
        $zipPath = Join-Path $CdiFixDir "bridge.zip"
        Invoke-WebRequest -Uri "http://www.icdia.co.uk/sw_app/vcd_on_cdi_411.zip" -OutFile $zipPath -UseBasicParsing
        Expand-Archive -Path $zipPath -DestinationPath $CdiFixDir -Force
        Remove-Item $zipPath -Force

        # Uppercase all filenames for CD-RTOS compliance
        Get-ChildItem -Path $CdiFixDir -File | ForEach-Object {
            $upper = $_.Name.ToUpper()
            if ($_.Name -cne $upper) {
                $tempName = "$upper.tmp"
                $tempPath = Join-Path $CdiFixDir $tempName
                Rename-Item -Path $_.FullName -NewName $tempName
                Rename-Item -Path $tempPath -NewName $upper
            }
        }
    }

    $cfgPath = Join-Path $CdiFixDir "CDI_VCD.CFG"
    if (-not (Test-Path $cfgPath)) {
@"
CONTROLS=ALL
CURCOL=YELLOW
PSDCURCOL=RED
PSDCURSHAPE=ARROW
CENTRTRACK=2
AUTOPLAY=AUTO_ON
DUALCHAN=DUAL_ON
TIMECODE_X=64
TIMECODE_Y=100
LOTID_X=64
LOTID_Y=64
ALBUM=STANDARD
"@ | Set-Content -Path $cfgPath -Encoding ASCII
    }
}

# --- 3. GENERATE VCD XML ---
function Generate-VcdXml {
    param($XmlFile, $VolumeId, $MpgFile)

    if ($UseCdiVcd) {
        $cdiDirFwd = ($CdiFixDir -replace "\\", "/")
@"
<?xml version="1.0"?>
<!DOCTYPE videocd PUBLIC "-//GNU//DTD VideoCD//EN" "http://www.gnu.org/software/vcdimager/videocd.dtd">
<videocd xmlns="http://www.gnu.org/software/vcdimager/1.0/" class="vcd" version="2.0">
  <info><album-id/><volume-count>1</volume-count><volume-number>1</volume-number><restriction>0</restriction></info>
  <pvd>
    <volume-id>$VolumeId</volume-id>
    <system-id>CD-RTOS CD-BRIDGE</system-id>
    <application-id>CDI/CDI_VCD.APP;1</application-id>
  </pvd>
  <filesystem>
    <folder><name>SEGMENT</name></folder>
    <folder>
      <name>CDI</name>
      <file src="$cdiDirFwd/CDI_IMAG.RTF" format="mixed"><name>CDI_IMAG.RTF</name></file>
      <file src="$cdiDirFwd/CDI_TEXT.FNT"><name>CDI_TEXT.FNT</name></file>
      <file src="$cdiDirFwd/CDI_VCD.APP"><name>CDI_VCD.APP</name></file>
      <file src="$cdiDirFwd/CDI_VCD.CFG"><name>CDI_VCD.CFG</name></file>
    </folder>
  </filesystem>
  <sequence-items>
    <sequence-item src="$MpgFile" id="sequence-00"><default-entry id="entry-000"/></sequence-item>
  </sequence-items>
</videocd>
"@ | Set-Content -Path $XmlFile -Encoding ASCII
    } else {
        $mistrName = (Split-Path $MistrApp -Leaf).ToUpper()
        $mistrFwd  = ($MistrApp -replace "\\", "/")
@"
<?xml version="1.0"?>
<!DOCTYPE videocd PUBLIC "-//GNU//DTD VideoCD//EN" "http://www.gnu.org/software/vcdimager/videocd.dtd">
<videocd xmlns="http://www.gnu.org/software/vcdimager/1.0/" class="vcd" version="2.0">
  <info><album-id/><volume-count>1</volume-count><volume-number>1</volume-number><restriction>0</restriction></info>
  <pvd>
    <volume-id>$VolumeId</volume-id>
    <system-id>CD-RTOS CD-BRIDGE</system-id>
    <application-id>CDI/$mistrName;1</application-id>
  </pvd>
  <filesystem>
    <folder><name>SEGMENT</name></folder>
    <folder>
      <name>CDI</name>
      <file src="$mistrFwd"><name>$mistrName</name></file>
    </folder>
  </filesystem>
  <sequence-items>
    <sequence-item src="$MpgFile" id="sequence-00"><default-entry id="entry-000"/></sequence-item>
  </sequence-items>
</videocd>
"@ | Set-Content -Path $XmlFile -Encoding ASCII
    }
}

# --- 4. PROCESS VIDEO ---
function Process-Video {
    param([System.IO.FileInfo]$File)

    $cleanName = ($File.BaseName -replace " ", "_") -replace "[^a-zA-Z0-9_-]", ""
    $logFile   = Join-Path $OutputDir "$cleanName.log"

    Write-Host "`nProcessing: $($File.Name)" -ForegroundColor Cyan
    "CD-i VCD Factory Log - $(Get-Date)`nFile: $($File.Name)" | Set-Content -Path $logFile -Encoding utf8

    # Detect framerate
    $rawFps = (& ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate -of default=noprint_wrappers=1:nokey=1 $File.FullName).Trim()
    if (-not $rawFps) {
        Write-Host "ERROR: Could not detect framerate." -ForegroundColor Red
        return
    }

    $parts = $rawFps -split "/"
    $fpsVal = if ($parts.Count -eq 2 -and [double]$parts[1] -ne 0) { [double]$parts[0] / [double]$parts[1] } else { [double]$parts[0] }
    $fpsInt = [math]::Round($fpsVal)

    $speedupVf = ""
    $speedupAf = ""

    if ($ForcePal) {
        $ffRate = "-r 25"; $tvStd = "-n p -F 3"; $res = "352:288"
        if ($fpsInt -eq 25 -or $fpsInt -eq 50) {
            $modeMsg = "PAL (25 fps)"
        } elseif (($fpsInt -eq 23 -or $fpsInt -eq 24) -and $PalSpeedup) {
            $modeMsg = "PAL Speedup (24 -> 25 fps)"
            $speedupVf = "setpts=24/25*PTS,"
            $speedupAf = "atempo=1.0416667,"
        } else {
            $modeMsg = "PAL (Forced 25 fps)"
        }
    } elseif ($ForceNtsc) {
        $res = "352:240"
        if ($fpsInt -eq 25 -and $NtscSlowdown) {
            $modeMsg = "NTSC Slowdown (25 -> 23.976 fps)"
            $ffRate = "-r 24000/1001"; $tvStd = "-n n -F 1"
            $speedupVf = "setpts=25025/24000*PTS,"
            $speedupAf = "atempo=0.959041,"
        } elseif ($fpsInt -lt 25) {
            $modeMsg = "NTSC FILM (23.976 fps)"
            $ffRate = "-r 24000/1001"; $tvStd = "-n n -F 1"
        } elseif ($fpsInt -eq 25 -or $fpsInt -eq 50) {
            $modeMsg = "NTSC VIDEO (Forced 29.97 fps)"
            $ffRate = "-r 30000/1001"; $tvStd = "-n n -F 4"
        } else {
            $modeMsg = "NTSC VIDEO (29.97 fps)"
            $ffRate = "-r 30000/1001"; $tvStd = "-n n -F 4"
        }
    } elseif ($fpsInt -eq 25 -and $NtscSlowdown) {
        $modeMsg = "NTSC Slowdown (25 -> 23.976 fps)"
        $ffRate = "-r 24000/1001"; $tvStd = "-n n -F 1"; $res = "352:240"
        $speedupVf = "setpts=25025/24000*PTS,"
        $speedupAf = "atempo=0.959041,"
    } elseif ($fpsInt -eq 25 -or $fpsInt -eq 50) {
        $modeMsg = "PAL (25 fps)"
        $ffRate = "-r 25"; $tvStd = "-n p -F 3"; $res = "352:288"
    } elseif ($fpsInt -lt 26 -and $PalSpeedup) {
        $modeMsg = "PAL Speedup (24 -> 25 fps)"
        $ffRate = "-r 25"; $tvStd = "-n p -F 3"; $res = "352:288"
        $speedupVf = "setpts=24/25*PTS,"
        $speedupAf = "atempo=1.0416667,"
    } elseif ($fpsInt -lt 26) {
        $modeMsg = "NTSC FILM (23.976 fps)"
        $ffRate = "-r 24000/1001"; $tvStd = "-n n -F 1"; $res = "352:240"
    } else {
        $modeMsg = "NTSC VIDEO (29.97 fps)"
        $ffRate = "-r 30000/1001"; $tvStd = "-n n -F 4"; $res = "352:240"
    }

    Write-Host "  Detected $fpsInt fps -> Mode: $modeMsg" -ForegroundColor Gray

    # Build filter chain & mpeg2enc options
    $crop = "crop=min(iw\,ih*4/3):min(ih\,iw*3/4)"
    if ($Fast) {
        $vf = "${speedupVf}${crop},scale=${res}:flags=bicubic"
        $m2Opts = "-v 0 -o temp_video.m1v -f 2 -b 1100 -q 8 -V 40 -K tmpgenc $tvStd -a 2 -g 15 -G 15 -4 2 -2 3"
    } else {
        $vf = "${speedupVf}hqdn3d=1.5:1.5:6:6,${crop},scale=${res}:flags=bicubic"
        $m2Opts = "-v 0 -o temp_video.m1v -f 2 -b 1100 -q 6 -V 40 -K tmpgenc $tvStd -a 2 -g 12 -G 12 -4 2 -2 1 -c"
    }

    # Encode Video via cmd.exe to preserve raw binary stdout pipe (chcp 65001 for UTF-8 log)
    Write-Host "  Encoding video..." -ForegroundColor Yellow
    $pipeCmd = "ffmpeg -y -v warning -i `"$($File.FullName)`" -vf `"$vf`" $ffRate -pix_fmt yuv420p -f yuv4mpegpipe - | mpeg2enc $m2Opts"
    cmd /c "chcp 65001 >nul && $pipeCmd 2>> `"$logFile`""

    if (-not (Test-Path "temp_video.m1v") -or (Get-Item "temp_video.m1v").Length -eq 0) {
        Write-Host "  ERROR: Video encoding failed. Check $logFile" -ForegroundColor Red
        return
    }

    # Encode Audio
    Write-Host "  Encoding audio..." -ForegroundColor Yellow
    $channels = if ($ForceMono) { 1 } else { 2 }
    $bitrate  = if ($ForceMono) { "128k" } else { "224k" }

    $afParts = @()
    if ($speedupAf) { $afParts += $speedupAf.TrimEnd(",") }
    if (-not $FastAudio) { $afParts += "loudnorm=I=-16:TP=-1.5:LRA=11" }

    $audioArgs = @("-y", "-v", "warning", "-i", $File.FullName)
    if ($afParts.Count -gt 0) { $audioArgs += @("-af", ($afParts -join ",")) }
    $audioArgs += @("-c:a", "mp2", "-ar", "44100", "-ac", $channels, "-b:a", $bitrate, "-vn", "-f", "mp2", "temp_audio.mp2")
    & ffmpeg @audioArgs 2>&1 | Out-File -FilePath $logFile -Append -Encoding utf8

    # Multiplex (Strict)
    Write-Host "  Multiplexing..." -ForegroundColor Yellow
    & mplex -f 1 -R11 -o "compliant.mpg" "temp_audio.mp2" "temp_video.m1v" 2>&1 | Out-File -FilePath $logFile -Append -Encoding utf8

    # Build Disc Image
    Write-Host "  Building VCD image..." -ForegroundColor Yellow
    Generate-VcdXml -XmlFile "videocd.xml" -VolumeId $cleanName -MpgFile "compliant.mpg"
    & vcdxbuild --progress "videocd.xml" 2>&1 | Out-File -FilePath $logFile -Append -Encoding utf8

    if (Test-Path "videocd.bin") {
        $binOut = Join-Path $OutputDir "$cleanName.bin"
        $cueOut = Join-Path $OutputDir "$cleanName.cue"
        Move-Item "videocd.bin" $binOut -Force
        (Get-Content "videocd.cue") -replace "videocd\.bin", "$cleanName.bin" | Set-Content $cueOut
        Remove-Item "videocd.cue" -Force
        Write-Host "  Created: $binOut" -ForegroundColor Green

        if (Get-Command "chdman" -ErrorAction SilentlyContinue) {
            $chdOut = Join-Path $OutputDir "$cleanName.chd"
            & chdman createcd -f -i $cueOut -o $chdOut 2>&1 | Out-File -FilePath $logFile -Append -Encoding utf8
            Write-Host "  Created: $chdOut" -ForegroundColor Green
        }
    } else {
        Write-Host "  ERROR: vcdxbuild failed. Check $logFile" -ForegroundColor Red
    }

    # Optional LAX version (without -R11)
    if ($Lax) {
        Write-Host "  Building LAX version (without -R11)..." -ForegroundColor Cyan
        & mplex -f 1 -o "compliant_lax.mpg" "temp_audio.mp2" "temp_video.m1v" 2>&1 | Out-File -FilePath $logFile -Append -Encoding utf8
        Generate-VcdXml -XmlFile "videocd_lax.xml" -VolumeId $cleanName -MpgFile "compliant_lax.mpg"
        & vcdxbuild --progress "videocd_lax.xml" 2>&1 | Out-File -FilePath $logFile -Append -Encoding utf8

        if (Test-Path "videocd.bin") {
            $binLax = Join-Path $OutputDir "${cleanName}_lax.bin"
            $cueLax = Join-Path $OutputDir "${cleanName}_lax.cue"
            Move-Item "videocd.bin" $binLax -Force
            (Get-Content "videocd.cue") -replace "videocd\.bin", "${cleanName}_lax.bin" | Set-Content $cueLax
            Remove-Item "videocd.cue" -Force

            if (Get-Command "chdman" -ErrorAction SilentlyContinue) {
                $chdLax = Join-Path $OutputDir "${cleanName}_lax.chd"
                & chdman createcd -f -i $cueLax -o $chdLax 2>&1 | Out-File -FilePath $logFile -Append -Encoding utf8
            }
        }
        Remove-Item "compliant_lax.mpg", "videocd_lax.xml" -ErrorAction SilentlyContinue
    }

    Remove-Item "temp_video.m1v", "temp_audio.mp2", "compliant.mpg", "videocd.xml" -ErrorAction SilentlyContinue
}

# --- MAIN ---
if (($ForcePal -and $ForceNtsc) -or ($ForceNtsc -and $PalSpeedup) -or ($ForcePal -and $NtscSlowdown) -or ($PalSpeedup -and $NtscSlowdown)) {
    Write-Host "ERROR: Conflicting TV standard flags. Use PAL flags (-ForcePal / -PalSpeedup) OR NTSC flags (-ForceNtsc / -NtscSlowdown), not both." -ForegroundColor Red
    exit 1
}

Check-Dependencies
if ($UseCdiVcd) { Setup-Bridge }
if (-not (Test-Path $InputDir))  { New-Item -ItemType Directory -Path $InputDir  | Out-Null }
if (-not (Test-Path $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir | Out-Null }

$skipExts = @(".chd", ".bin", ".cue", ".iso", ".log")
$files = Get-ChildItem -Path $InputDir -File | Where-Object { $skipExts -notcontains $_.Extension.ToLower() }

if ($files.Count -eq 0) {
    Write-Host "Input folder is empty. Place videos in $InputDir and re-run." -ForegroundColor Yellow
    exit 0
}

foreach ($f in $files) {
    $hasVideo = & ffprobe -v error -select_streams v:0 -show_entries stream=codec_type -of csv=p=0 $f.FullName 2>$null
    if ($hasVideo -match "video") {
        Process-Video -File $f
    }
}

Write-Host "`nBATCH COMPLETE!" -ForegroundColor Green
