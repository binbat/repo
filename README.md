# repo
Some binary package


For example: `frp`

```bash
pushd frp
make ARCH=arm64
make clean ARCH=arm64
popd
```

## FFmpeg for live777

The `ffmpeg-webrtc` release contains FFmpeg 8.1.2 with WHIP support, shared
libraries, headers, and relocatable `pkg-config` files for live777's rsmpeg
builds. Linux archives link codec dependencies into the FFmpeg libraries,
macOS archives include the codec dylibs, and Windows archives include the vcpkg
runtime DLLs.

### Linux

Download and unpack the prebuilt archive instead of compiling FFmpeg in CI:

```bash
VERSION=8.1.2
ARCH=amd64
ARCHIVE="ffmpeg-webrtc_${VERSION}-1_${ARCH}.tar.gz"
gh release download "release-ffmpeg-webrtc-v${VERSION}" \
  --repo binbat/repo --pattern "${ARCHIVE}"
mkdir -p ffmpeg-install
tar -xzf "${ARCHIVE}" -C ffmpeg-install

export PATH="$PWD/ffmpeg-install/bin:$PATH"
export FFMPEG_PKG_CONFIG_PATH="$PWD/ffmpeg-install/lib/pkgconfig"
export PKG_CONFIG_PATH="$FFMPEG_PKG_CONFIG_PATH"
export FFMPEG_LINK_MODE=dynamic
export LD_LIBRARY_PATH="$PWD/ffmpeg-install/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
```

Use `ARCH=arm64` on AArch64. The release also provides `.deb` packages.

### macOS

Use `macos-amd64` on Intel Macs and `macos-arm64` on Apple Silicon, then set
`DYLD_LIBRARY_PATH` instead of `LD_LIBRARY_PATH`. Codec dylibs and their license
notices are included, so no Homebrew packages are required at runtime. The
`macos-*-homebrew` archives contain matching source caches and formula metadata
for diagnostics source packaging.

### Windows

Use `windows-amd64`. Add `ffmpeg-install/bin` and
`ffmpeg-install/tools/ffmpeg` to `PATH`, and set `FFMPEG_INCLUDE_DIR` to
`ffmpeg-install/include`, `FFMPEG_LIBS_DIR` to `ffmpeg-install/lib`, and
`FFMPEG_LINK_MODE=dynamic`. The `windows-amd64-vcpkg` archive contains the
matching vcpkg source cache and metadata for diagnostics source packaging.
