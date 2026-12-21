#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
VERSION=${1:-8.1.2}
RELEASE=${2:-1}
SOURCE_DIR="${ROOT}/src/ffmpeg-${VERSION}"
PREFIX="${ROOT}/src/prefix"
PACKAGE_DIR="${ROOT}/src/package"

case $(uname -m) in
    x86_64) ARCH=amd64 ;;
    arm64) ARCH=arm64 ;;
    *) echo "Unsupported macOS architecture: $(uname -m)" >&2; exit 1 ;;
esac

brew untap aws/tap 2>/dev/null || true
packages=(pkg-config nasm yasm libvpx x264 x265 svt-av1 dav1d opus openssl)
missing=()
for package in "${packages[@]}"; do
    brew list --formula --versions "${package}" >/dev/null 2>&1 || missing+=("${package}")
done
if ((${#missing[@]})); then
    brew install "${missing[@]}" || {
        brew link --overwrite python@3.15 || true
        brew install "${missing[@]}"
    }
fi

rm -rf "${SOURCE_DIR}" "${PREFIX}" "${PACKAGE_DIR}"
git clone --depth 1 --branch "n${VERSION}" https://github.com/FFmpeg/FFmpeg "${SOURCE_DIR}"

cd "${SOURCE_DIR}"
PKG_CONFIG_PATH="$(brew --prefix openssl)/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export PKG_CONFIG_PATH
./configure \
    --prefix="${PREFIX}" \
    --enable-gpl \
    --enable-version3 \
    --enable-shared \
    --disable-static \
    --enable-libvpx \
    --enable-libx264 \
    --enable-libx265 \
    --enable-libsvtav1 \
    --enable-libdav1d \
    --enable-libopus \
    --enable-openssl \
    --enable-protocol=dtls \
    --enable-muxer=whip \
    --disable-doc \
    --disable-debug \
    --disable-ffplay
make REVISION="${VERSION}" -j"$(sysctl -n hw.ncpu)"
make REVISION="${VERSION}" install

mkdir -p "${PACKAGE_DIR}/bin" "${PACKAGE_DIR}/include" "${PACKAGE_DIR}/lib/pkgconfig"
cp -R "${PREFIX}/bin/ffmpeg" "${PREFIX}/bin/ffprobe" "${PACKAGE_DIR}/bin/"
cp -R "${PREFIX}"/include/libav* "${PREFIX}"/include/libsw* "${PACKAGE_DIR}/include/"
cp -R "${PREFIX}"/lib/*.dylib "${PACKAGE_DIR}/lib/"
cp -R "${PREFIX}"/lib/pkgconfig/libav*.pc "${PREFIX}"/lib/pkgconfig/libsw*.pc \
    "${PACKAGE_DIR}/lib/pkgconfig/"

for pc in "${PACKAGE_DIR}/lib/pkgconfig/"*.pc; do
    sed -i '' \
        -e "s|^prefix=.*|prefix=\${pcfiledir}/../..|" \
        -e "s|${PREFIX}|\${prefix}|g" \
        "${pc}"
done

while IFS= read -r target; do
    name=${target##*/}
    if [[ ${target} == *.dylib ]]; then
        install_name_tool -id "@rpath/${name}" "${target}"
        install_name_tool -add_rpath "@loader_path" "${target}"
    else
        install_name_tool -add_rpath "@executable_path/../lib" "${target}"
    fi
    while IFS= read -r library; do
        library=${library##*/}
        install_name_tool -change "${PREFIX}/lib/${library}" "@rpath/${library}" "${target}"
    done < <(find "${PACKAGE_DIR}/lib" -name '*.dylib')
done < <(find "${PACKAGE_DIR}/bin" "${PACKAGE_DIR}/lib" -type f \( -name '*.dylib' -o -name ffmpeg -o -name ffprobe \))

if find "${PACKAGE_DIR}/bin" "${PACKAGE_DIR}/lib" -type f \( -name '*.dylib' -o -name ffmpeg -o -name ffprobe \) \
    -exec otool -L {} \; | grep -F "${PREFIX}" >/dev/null; then
    echo "Found a non-relocatable FFmpeg library reference" >&2
    exit 1
fi

ARCHIVE="ffmpeg-webrtc_${VERSION}-${RELEASE}_macos-${ARCH}.tar.gz"
tar -czf "${ROOT}/${ARCHIVE}" -C "${PACKAGE_DIR}" .

VERIFY_DIR="${ROOT}/src/verify"
rm -rf "${VERIFY_DIR}"
mkdir -p "${VERIFY_DIR}"
tar -xzf "${ROOT}/${ARCHIVE}" -C "${VERIFY_DIR}"
DYLD_LIBRARY_PATH="${VERIFY_DIR}/lib" "${VERIFY_DIR}/bin/ffmpeg" -version
DYLD_LIBRARY_PATH="${VERIFY_DIR}/lib" "${VERIFY_DIR}/bin/ffmpeg" -hide_banner -h muxer=whip >/dev/null
PKG_CONFIG_PATH="${VERIFY_DIR}/lib/pkgconfig" pkg-config --cflags --libs libavformat
rm -rf "${VERIFY_DIR}"
printf '%s\n' "${ROOT}/${ARCHIVE}"
