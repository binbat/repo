param(
    [string]$Version = "8.1.2",
    [string]$Release = "2"
)

$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot
$VcpkgRoot = Join-Path $Root "src/vcpkg"
$VcpkgExe = Join-Path $VcpkgRoot "vcpkg.exe"
$Installed = Join-Path $VcpkgRoot "installed/x64-windows"
$PackageDir = Join-Path $Root "src/package"

if (-not (Test-Path -LiteralPath (Join-Path $VcpkgRoot ".git") -PathType Container)) {
    New-Item -ItemType Directory -Path (Join-Path $Root "src") -Force | Out-Null
    & git clone --depth 1 --branch 2026.07.29 https://github.com/microsoft/vcpkg $VcpkgRoot
    if ($LASTEXITCODE -ne 0) { throw "Unable to clone vcpkg" }
}
if (-not (Test-Path -LiteralPath $VcpkgExe -PathType Leaf)) {
    & (Join-Path $VcpkgRoot "bootstrap-vcpkg.bat")
    if ($LASTEXITCODE -ne 0) { throw "Unable to bootstrap vcpkg" }
}

$env:VCPKG_OVERLAY_PORTS = Join-Path $Root "vcpkg-overlays"
& $VcpkgExe install "ffmpeg[dav1d,opus,svt-av1,vpx,x264,x265]:x64-windows"
if ($LASTEXITCODE -ne 0) { throw "Unable to build FFmpeg with vcpkg" }

& choco install ffmpeg --version=$Version -y --no-progress
if ($LASTEXITCODE -ne 0) { throw "Unable to install the FFmpeg CLI" }
$FfmpegExe = Get-ChildItem -LiteralPath (Join-Path $env:ChocolateyInstall "lib/ffmpeg/tools") `
    -Recurse -Filter "ffmpeg.exe" -File | Sort-Object FullName | Select-Object -First 1
if (-not $FfmpegExe) { throw "Unable to locate the installed ffmpeg.exe" }
$FfprobeExe = Join-Path $FfmpegExe.DirectoryName "ffprobe.exe"
if (-not (Test-Path -LiteralPath $FfprobeExe -PathType Leaf)) { throw "Unable to locate ffprobe.exe" }
$CliLicense = Join-Path $FfmpegExe.DirectoryName "../LICENSE"
if (-not (Test-Path -LiteralPath $CliLicense -PathType Leaf)) { throw "Unable to locate the FFmpeg CLI license" }

Remove-Item -LiteralPath $PackageDir -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path $PackageDir | Out-Null
Copy-Item -LiteralPath (Join-Path $Installed "include") -Destination $PackageDir -Recurse
Copy-Item -LiteralPath (Join-Path $Installed "lib") -Destination $PackageDir -Recurse
Copy-Item -LiteralPath (Join-Path $Installed "bin") -Destination $PackageDir -Recurse
Copy-Item -LiteralPath (Join-Path $Installed "share") -Destination $PackageDir -Recurse

$PkgconfDir = Join-Path $Installed "tools/pkgconf"
if (Test-Path -LiteralPath $PkgconfDir -PathType Container) {
    New-Item -ItemType Directory -Path (Join-Path $PackageDir "tools") -Force | Out-Null
    Copy-Item -LiteralPath $PkgconfDir -Destination (Join-Path $PackageDir "tools") -Recurse
}
$CliDir = Join-Path $PackageDir "tools/ffmpeg"
New-Item -ItemType Directory -Path $CliDir -Force | Out-Null
Copy-Item -LiteralPath $FfmpegExe.FullName -Destination $CliDir
Copy-Item -LiteralPath $FfprobeExe -Destination $CliDir
Copy-Item -LiteralPath $CliLicense -Destination $CliDir

$Archive = "ffmpeg-webrtc_${Version}-${Release}_windows-amd64.tar.gz"
& tar -czf (Join-Path $Root $Archive) -C $PackageDir .
if ($LASTEXITCODE -ne 0) { throw "Unable to create the Windows binary archive" }

$OverlayDest = Join-Path $VcpkgRoot "overlays"
Remove-Item -LiteralPath $OverlayDest -Recurse -Force -ErrorAction SilentlyContinue
Copy-Item -LiteralPath (Join-Path $Root "vcpkg-overlays") -Destination $OverlayDest -Recurse

$SourceArchive = "ffmpeg-webrtc_${Version}-${Release}_windows-amd64-vcpkg.tar.gz"
& tar -czf (Join-Path $Root $SourceArchive) `
    --exclude=./buildtrees `
    --exclude=./packages `
    --exclude=./installed/x64-windows `
    -C $VcpkgRoot .
if ($LASTEXITCODE -ne 0) { throw "Unable to create the vcpkg source archive" }

$VerifyDir = Join-Path $Root "src/verify"
Remove-Item -LiteralPath $VerifyDir -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path $VerifyDir | Out-Null
& tar -xzf (Join-Path $Root $Archive) -C $VerifyDir
if ($LASTEXITCODE -ne 0) { throw "Unable to unpack the Windows binary archive for verification" }
foreach ($Library in @("avcodec", "avdevice", "avfilter", "avformat", "avutil", "swresample", "swscale")) {
    if (-not (Test-Path -LiteralPath (Join-Path $VerifyDir "lib/$Library.lib") -PathType Leaf)) {
        throw "Missing import library: $Library.lib"
    }
    if (@(Get-ChildItem -LiteralPath (Join-Path $VerifyDir "bin") -Filter "$Library*.dll" -File).Count -eq 0) {
        throw "Missing runtime library: $Library"
    }
}
& (Join-Path $VerifyDir "tools/ffmpeg/ffmpeg.exe") -version
if ($LASTEXITCODE -ne 0) { throw "The packaged ffmpeg.exe failed to run" }
& (Join-Path $VerifyDir "tools/ffmpeg/ffmpeg.exe") -hide_banner -h muxer=whip
if ($LASTEXITCODE -ne 0) { throw "The packaged ffmpeg.exe has no WHIP muxer" }
Remove-Item -LiteralPath $VerifyDir -Recurse -Force

$SourceEntries = @(& tar -tzf (Join-Path $Root $SourceArchive))
foreach ($Required in @("./vcpkg.exe", "./.git/HEAD", "./installed/vcpkg/status", "./overlays/x264/portfile.cmake", "./overlays/dav1d/portfile.cmake")) {
    if ($SourceEntries -notcontains $Required) { throw "The vcpkg source archive is missing $Required" }
}
if (-not ($SourceEntries | Where-Object { $_ -match "ffmpeg" })) {
    throw "The vcpkg source archive has no FFmpeg source cache"
}
if (-not ($SourceEntries | Where-Object { $_ -match "x264" })) {
    throw "The vcpkg source archive has no x264 source cache"
}

Write-Output (Join-Path $Root $Archive)
Write-Output (Join-Path $Root $SourceArchive)
