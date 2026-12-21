#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
VERSION=${1:-8.1.2}
RELEASE=${2:-1}
SOURCE_DIR="${ROOT}/src/ffmpeg-${VERSION}"
PREFIX="${ROOT}/src/prefix"
PACKAGE_DIR="${ROOT}/src/package"
SOURCE_PACKAGE_DIR="${ROOT}/src/homebrew-package"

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

rm -rf "${SOURCE_DIR}" "${PREFIX}" "${PACKAGE_DIR}" "${SOURCE_PACKAGE_DIR}"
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

HOMEBREW_PREFIXES=()
stage_dependencies() {
    local queue=("${PACKAGE_DIR}/bin/ffmpeg" "${PACKAGE_DIR}/bin/ffprobe")
    local current dependency name resolved candidate cellar real relative formula version keg
    local homebrew_lib seen=$'\n'
    homebrew_lib=$(brew --prefix)/lib
    cellar=$(brew --cellar)

    while IFS= read -r candidate; do
        queue+=("${candidate}")
    done < <(find "${PACKAGE_DIR}/lib" -type f -name '*.dylib')

    while ((${#queue[@]})); do
        current=${queue[0]}
        queue=("${queue[@]:1}")
        [[ ${seen} == *$'\n'"${current}"$'\n'* ]] && continue
        seen+="${current}"$'\n'

        if [[ $(dirname "${current}") == "${PACKAGE_DIR}/lib" ]]; then
            install_name_tool -id "@rpath/${current##*/}" "${current}"
            install_name_tool -add_rpath "@loader_path" "${current}"
        else
            install_name_tool -add_rpath "@executable_path/../lib" "${current}"
        fi

        while IFS= read -r dependency; do
            resolved=
            case ${dependency} in
                /usr/lib/* | /System/*) continue ;;
                @rpath/* | @executable_path/*)
                    name=${dependency#*/}
                    for candidate in "${PACKAGE_DIR}/lib/${name}" "${homebrew_lib}/${name}"; do
                        if [[ -e ${candidate} ]]; then
                            resolved=${candidate}
                            break
                        fi
                    done
                    ;;
                @loader_path/*)
                    name=${dependency#@loader_path/}
                    resolved=$(dirname "${current}")/${name}
                    ;;
                /*) resolved=${dependency} ;;
                *) echo "Unsupported dependency reference ${dependency} in ${current}" >&2; return 1 ;;
            esac
            [[ -n ${resolved} && -e ${resolved} ]] || { echo "Missing dependency: ${dependency} (${current})" >&2; return 1; }
            name=${resolved##*/}
            real=$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "${resolved}")
            if [[ ${real} == "${cellar}/"* ]]; then
                relative=${real#"${cellar}"/}
                formula=${relative%%/*}
                version=${relative#*/}
                version=${version%%/*}
                keg=${cellar}/${formula}/${version}
                if [[ ${seen} != *$'\n'"formula:${keg}"$'\n'* ]]; then
                    seen+="formula:${keg}"$'\n'
                    HOMEBREW_PREFIXES+=("${keg}")
                fi
            fi
            if [[ ! -e ${PACKAGE_DIR}/lib/${name} ]]; then
                cp -L "${resolved}" "${PACKAGE_DIR}/lib/${name}"
                chmod u+w "${PACKAGE_DIR}/lib/${name}"
                queue+=("${PACKAGE_DIR}/lib/${name}")
            fi
            if [[ ${dependency} != "@rpath/${name}" ]]; then
                install_name_tool -change "${dependency}" "@rpath/${name}" "${current}"
            fi
        done < <(otool -L "${current}" | tail -n +2 | awk '{print $1}')
    done
}

stage_homebrew_metadata() {
    local formula prefix cache destination actual cellar relative url expected cache_name
    cellar=$(brew --cellar)
    mkdir -p "${PACKAGE_DIR}/licenses/homebrew" "${SOURCE_PACKAGE_DIR}/homebrew/downloads" \
        "${SOURCE_PACKAGE_DIR}/homebrew/formula"
    printf 'kind\tname\tversion\tpath\n' > "${SOURCE_PACKAGE_DIR}/homebrew/SOURCES.tsv"

    for prefix in "${HOMEBREW_PREFIXES[@]}"; do
        relative=${prefix#"${cellar}"/}
        formula=${relative%%/*}
        actual=${prefix##*/}
        mkdir -p "${PACKAGE_DIR}/licenses/homebrew/${formula}"
        while IFS= read -r candidate; do
            destination=${PACKAGE_DIR}/licenses/homebrew/${formula}/${candidate#"${prefix}"/}
            mkdir -p "${destination%/*}"
            cp -L "${candidate}" "${destination}"
        done < <(find -L "${prefix}" -type f \( -iname 'COPYING*' -o -iname 'LICENSE*' -o -iname 'NOTICE*' \) -print)
        cp "${prefix}/INSTALL_RECEIPT.json" "${PACKAGE_DIR}/licenses/homebrew/${formula}/INSTALL_RECEIPT.json"

        destination=${SOURCE_PACKAGE_DIR}/homebrew/formula/${formula}
        mkdir -p "${destination}"
        cp "${prefix}/.brew/${formula}.rb" "${destination}/${formula}.rb"
        printf '{"formulae":[{"name":"%s","versions":{"stable":"%s"},"revision":0}]}\n' \
            "${formula}" "${actual}" > "${destination}/info.json"
        cp "${prefix}/INSTALL_RECEIPT.json" "${destination}/INSTALL_RECEIPT.json"
        url=$(sed -n 's/^[[:space:]]*url "\([^"]*\)".*$/\1/p' "${prefix}/.brew/${formula}.rb" | head -n 1)
        expected=$(sed -n 's/^[[:space:]]*sha256 "\([^"]*\)".*$/\1/p' "${prefix}/.brew/${formula}.rb" | head -n 1)
        [[ -n ${url} ]] || { echo "Missing source URL for ${formula}" >&2; return 1; }
        cache_name=${url##*/}
        cache_name=${cache_name%%\?*}
        cache=${SOURCE_PACKAGE_DIR}/homebrew/downloads/${cache_name}
        curl --fail --location --retry 3 --silent --show-error --output "${cache}" "${url}"
        if [[ -n ${expected} ]]; then
            printf '%s  %s\n' "${expected}" "${cache}" | shasum -a 256 -c -
        fi
        printf 'homebrew-formula\t%s\t%s\thomebrew/formula/%s\n' "${formula}" "${actual}" "${formula}" \
            >> "${SOURCE_PACKAGE_DIR}/homebrew/SOURCES.tsv"
        printf 'homebrew-source\t%s\t%s\thomebrew/downloads/%s\n' "${formula}" "${actual}" "${cache##*/}" \
            >> "${SOURCE_PACKAGE_DIR}/homebrew/SOURCES.tsv"
    done
}

stage_dependencies
stage_homebrew_metadata

while IFS= read -r target; do
    while IFS= read -r dependency; do
        case ${dependency} in
            @rpath/* | /usr/lib/* | /System/*) ;;
            *) echo "Non-relocatable dependency ${dependency} in ${target}" >&2; exit 1 ;;
        esac
    done < <(otool -L "${target}" | tail -n +2 | awk '{print $1}')
done < <(find "${PACKAGE_DIR}/bin" "${PACKAGE_DIR}/lib" -type f \( -name '*.dylib' -o -name ffmpeg -o -name ffprobe \))

ARCHIVE="ffmpeg-webrtc_${VERSION}-${RELEASE}_macos-${ARCH}.tar.gz"
SOURCE_ARCHIVE="ffmpeg-webrtc_${VERSION}-${RELEASE}_macos-${ARCH}-homebrew.tar.gz"
tar -czf "${ROOT}/${ARCHIVE}" -C "${PACKAGE_DIR}" .
tar -czf "${ROOT}/${SOURCE_ARCHIVE}" -C "${SOURCE_PACKAGE_DIR}" .

VERIFY_DIR="${ROOT}/src/verify"
rm -rf "${VERIFY_DIR}"
mkdir -p "${VERIFY_DIR}"
tar -xzf "${ROOT}/${ARCHIVE}" -C "${VERIFY_DIR}"
DYLD_LIBRARY_PATH="${VERIFY_DIR}/lib" "${VERIFY_DIR}/bin/ffmpeg" -version
DYLD_LIBRARY_PATH="${VERIFY_DIR}/lib" "${VERIFY_DIR}/bin/ffmpeg" -hide_banner -h muxer=whip >/dev/null
PKG_CONFIG_PATH="${VERIFY_DIR}/lib/pkgconfig" pkg-config --cflags --libs libavformat
rm -rf "${VERIFY_DIR}"
printf '%s\n' "${ROOT}/${ARCHIVE}" "${ROOT}/${SOURCE_ARCHIVE}"
