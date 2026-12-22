#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
DOWNLOAD_DIR="${ROOT}/download"
SRC_DIR="${ROOT}/src"
PREFIX="${SRC_DIR}/prefix"
PACKAGE_DIR="${SRC_DIR}/package"
SOURCE_PACKAGE_DIR="${SRC_DIR}/source-package"

AOM_VERSION=3.13.2
DAV1D_VERSION=1.5.3
OPENSSL_VERSION=3.5.10
OPUS_VERSION=1.6.1
RAV1E_VERSION=0.8.1
SVT_AV1_VERSION=2.3.0
VPX_VERSION=1.15.2
X264_VERSION=c24e06c2e184345ceb33eb20a15d1024d9fd3497
X265_VERSION=4.1
CARGO_C_VERSION=0.10.28

fetch() {
    wget -O "${DOWNLOAD_DIR}/$1" "$2"
}

extract() {
    local archive=$1
    local directory=$2
    local strip_components=${3:-1}
    mkdir -p "${SRC_DIR}/${directory}"
    tar -xf "${DOWNLOAD_DIR}/${archive}" -C "${SRC_DIR}/${directory}" --strip-components="${strip_components}"
}

download() {
    local ffmpeg_version=$1
    mkdir -p "${DOWNLOAD_DIR}"
    fetch "ffmpeg-${ffmpeg_version}.tar.gz" "https://github.com/FFmpeg/FFmpeg/archive/refs/tags/n${ffmpeg_version}.tar.gz"
    fetch "openssl-${OPENSSL_VERSION}.tar.gz" "https://www.openssl.org/source/openssl-${OPENSSL_VERSION}.tar.gz"
    fetch "aom-${AOM_VERSION}.tar.gz" "https://aomedia.googlesource.com/aom/+archive/refs/tags/v${AOM_VERSION}.tar.gz"
    fetch "dav1d-${DAV1D_VERSION}.tar.gz" "https://code.videolan.org/videolan/dav1d/-/archive/${DAV1D_VERSION}/dav1d-${DAV1D_VERSION}.tar.gz"
    fetch "opus-${OPUS_VERSION}.tar.gz" "https://downloads.xiph.org/releases/opus/opus-${OPUS_VERSION}.tar.gz"
    fetch "rav1e-${RAV1E_VERSION}.tar.gz" "https://github.com/xiph/rav1e/archive/refs/tags/v${RAV1E_VERSION}.tar.gz"
    fetch "svt-av1-${SVT_AV1_VERSION}.tar.gz" "https://gitlab.com/AOMediaCodec/SVT-AV1/-/archive/v${SVT_AV1_VERSION}/SVT-AV1-v${SVT_AV1_VERSION}.tar.gz"
    fetch "vpx-${VPX_VERSION}.tar.gz" "https://github.com/webmproject/libvpx/archive/refs/tags/v${VPX_VERSION}.tar.gz"
    fetch "x264-${X264_VERSION}.tar.gz" "https://github.com/mirror/x264/archive/${X264_VERSION}.tar.gz"
    fetch "x265-${X265_VERSION}.tar.gz" "https://github.com/Multicorewareinc/x265/releases/download/${X265_VERSION}/x265_${X265_VERSION}.tar.gz"
    fetch "cargo-c-${CARGO_C_VERSION}.tar.gz" "https://github.com/lu-zero/cargo-c/releases/download/v${CARGO_C_VERSION}/cargo-c-x86_64-unknown-linux-musl.tar.gz"

    extract "ffmpeg-${ffmpeg_version}.tar.gz" "ffmpeg-${ffmpeg_version}"
    extract "openssl-${OPENSSL_VERSION}.tar.gz" "openssl-${OPENSSL_VERSION}"
    extract "aom-${AOM_VERSION}.tar.gz" "aom-${AOM_VERSION}" 0
    extract "dav1d-${DAV1D_VERSION}.tar.gz" "dav1d-${DAV1D_VERSION}"
    extract "opus-${OPUS_VERSION}.tar.gz" "opus-${OPUS_VERSION}"
    extract "rav1e-${RAV1E_VERSION}.tar.gz" "rav1e-${RAV1E_VERSION}"
    extract "svt-av1-${SVT_AV1_VERSION}.tar.gz" "svt-av1-${SVT_AV1_VERSION}"
    extract "vpx-${VPX_VERSION}.tar.gz" "vpx-${VPX_VERSION}"
    extract "x264-${X264_VERSION}.tar.gz" "x264-${X264_VERSION}"
    extract "x265-${X265_VERSION}.tar.gz" "x265-${X265_VERSION}"
    extract "cargo-c-${CARGO_C_VERSION}.tar.gz" tools 0

    mkdir -p "${SRC_DIR}/rav1e-${RAV1E_VERSION}/.cargo"
    (cd "${SRC_DIR}/rav1e-${RAV1E_VERSION}" && cargo vendor vendor >> .cargo/config.toml)
    tar -czf "${DOWNLOAD_DIR}/rav1e-${RAV1E_VERSION}-cargo-vendor.tar.gz" \
        -C "${SRC_DIR}/rav1e-${RAV1E_VERSION}" .cargo/config.toml vendor
}

build() {
    local arch=$1
    local ffmpeg_version=$2
    local jobs=$3
    local cross_prefix
    local cross_compile=()
    local ffmpeg_arch
    local ffmpeg_target
    local host
    local openssl_target
    local rust_target
    local vpx_target
    local vpx_as=()
    local meson_cross=()

    case "${arch}" in
        amd64)
            cross_prefix=
            ffmpeg_arch=x86
            ffmpeg_target=x86_64
            host=x86_64-linux-gnu
            openssl_target=linux-x86_64
            rust_target=x86_64-unknown-linux-gnu
            vpx_target=x86_64-linux-gcc
            vpx_as=(--as=nasm)
            ;;
        arm64)
            cross_prefix=aarch64-linux-gnu-
            cross_compile=(--enable-cross-compile)
            ffmpeg_arch=aarch64
            ffmpeg_target=aarch64
            host=aarch64-linux-gnu
            openssl_target=linux-aarch64
            rust_target=aarch64-unknown-linux-gnu
            vpx_target=arm64-linux-gcc
            cat > "${SRC_DIR}/meson-cross-arm64.ini" <<'EOF'
[binaries]
c = 'aarch64-linux-gnu-gcc'
cpp = 'aarch64-linux-gnu-g++'
ar = 'aarch64-linux-gnu-ar'
strip = 'aarch64-linux-gnu-strip'
pkg-config = 'pkg-config'

[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'
EOF
            meson_cross=(--cross-file="${SRC_DIR}/meson-cross-arm64.ini")
            ;;
        *)
            echo "Unsupported ARCH=${arch}. Only Supported Arch: amd64 arm64" >&2
            return 1
            ;;
    esac

    unset ARCH TARGET VERSION RELEASE MAKEFLAGS MFLAGS MAKEOVERRIDES
    export PKG_CONFIG_PATH="${PREFIX}/lib/pkgconfig"
    export PKG_CONFIG_LIBDIR="${PREFIX}/lib/pkgconfig"
    export PKG_CONFIG_ALL_STATIC=1

    local cmake_args=(
        -DCMAKE_SYSTEM_NAME=Linux
        -DCMAKE_SYSTEM_PROCESSOR="${ffmpeg_target}"
        -DCMAKE_C_COMPILER="${cross_prefix}gcc"
        -DCMAKE_CXX_COMPILER="${cross_prefix}g++"
        -DCMAKE_INSTALL_PREFIX="${PREFIX}"
        -DCMAKE_INSTALL_LIBDIR=lib
        -DCMAKE_BUILD_TYPE=Release
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON
        -DBUILD_SHARED_LIBS=OFF
    )

    cd "${SRC_DIR}/openssl-${OPENSSL_VERSION}"
    ./Configure "${openssl_target}" \
        --cross-compile-prefix="${cross_prefix}" \
        --prefix="${PREFIX}" \
        --libdir=lib \
        -fPIC \
        no-apps \
        no-module \
        no-shared \
        no-tests
    make -j"${jobs}"
    make install_sw

    cd "${SRC_DIR}/x264-${X264_VERSION}"
    ./configure \
        --host="${host}" \
        --cross-prefix="${cross_prefix}" \
        --prefix="${PREFIX}" \
        --enable-static \
        --disable-shared \
        --enable-pic \
        --disable-cli \
        --disable-opencl
    make -j"${jobs}"
    make install

    sed -i \
        -e 's/cmake_policy(SET CMP0025 OLD)/cmake_policy(SET CMP0025 NEW)/' \
        -e 's/cmake_policy(SET CMP0054 OLD)/cmake_policy(SET CMP0054 NEW)/' \
        -e 's/cmake_minimum_required (VERSION 2.8.8)/cmake_minimum_required (VERSION 3.5)/' \
        "${SRC_DIR}/x265-${X265_VERSION}/source/CMakeLists.txt"
    cmake -S "${SRC_DIR}/x265-${X265_VERSION}/source" -B "${SRC_DIR}/x265-${X265_VERSION}/build" \
        "${cmake_args[@]}" \
        -DENABLE_SHARED=OFF \
        -DENABLE_CLI=OFF \
        -DENABLE_LIBNUMA=OFF \
        -DENABLE_PIC=ON
    cmake --build "${SRC_DIR}/x265-${X265_VERSION}/build" -j "${jobs}"
    cmake --install "${SRC_DIR}/x265-${X265_VERSION}/build"

    cmake -S "${SRC_DIR}/aom-${AOM_VERSION}" -B "${SRC_DIR}/aom-${AOM_VERSION}/build" \
        "${cmake_args[@]}" \
        -DENABLE_DOCS=OFF \
        -DENABLE_EXAMPLES=OFF \
        -DENABLE_TESTDATA=OFF \
        -DENABLE_TESTS=OFF \
        -DENABLE_TOOLS=OFF
    cmake --build "${SRC_DIR}/aom-${AOM_VERSION}/build" -j "${jobs}"
    cmake --install "${SRC_DIR}/aom-${AOM_VERSION}/build"

    meson setup "${SRC_DIR}/dav1d-${DAV1D_VERSION}/build" "${SRC_DIR}/dav1d-${DAV1D_VERSION}" \
        "${meson_cross[@]}" \
        --prefix="${PREFIX}" \
        --libdir=lib \
        --buildtype=release \
        --default-library=static \
        -Db_pic=true \
        -Denable_tools=false \
        -Denable_tests=false \
        -Denable_docs=false
    ninja -C "${SRC_DIR}/dav1d-${DAV1D_VERSION}/build" -j "${jobs}"
    ninja -C "${SRC_DIR}/dav1d-${DAV1D_VERSION}/build" install

    cmake -S "${SRC_DIR}/svt-av1-${SVT_AV1_VERSION}" -B "${SRC_DIR}/svt-av1-${SVT_AV1_VERSION}/build" \
        "${cmake_args[@]}" \
        -DBUILD_APPS=OFF \
        -DBUILD_TESTING=OFF
    cmake --build "${SRC_DIR}/svt-av1-${SVT_AV1_VERSION}/build" -j "${jobs}"
    cmake --install "${SRC_DIR}/svt-av1-${SVT_AV1_VERSION}/build"

    cd "${SRC_DIR}/vpx-${VPX_VERSION}"
    CROSS="${cross_prefix}" ./configure \
        --target="${vpx_target}" \
        --prefix="${PREFIX}" \
        "${vpx_as[@]}" \
        --enable-static \
        --disable-shared \
        --disable-docs \
        --disable-examples \
        --disable-tools \
        --disable-unit-tests \
        --enable-pic \
        --enable-vp8 \
        --enable-vp9 \
        --enable-vp9-highbitdepth
    make -j"${jobs}"
    make install

    cd "${SRC_DIR}/opus-${OPUS_VERSION}"
    ./configure \
        --host="${host}" \
        --prefix="${PREFIX}" \
        --enable-static \
        --disable-shared \
        --with-pic \
        --disable-doc \
        --disable-extra-programs \
        --disable-tests
    make -j"${jobs}"
    make install

    local rust_env=${rust_target//-/_}
    local rust_env_upper=${rust_env^^}
    export "CC_${rust_env}=${cross_prefix}gcc"
    export "AR_${rust_env}=${cross_prefix}ar"
    export "CARGO_TARGET_${rust_env_upper}_LINKER=${cross_prefix}gcc"
    cd "${SRC_DIR}/rav1e-${RAV1E_VERSION}"
    "${SRC_DIR}/tools/cargo-cinstall" cinstall \
        --offline \
        --release \
        --library-type=staticlib \
        --target="${rust_target}" \
        --prefix="${PREFIX}" \
        --libdir=lib \
        --no-default-features \
        --features=asm,threading

    cd "${SRC_DIR}/ffmpeg-${ffmpeg_version}"
    ./configure \
        --prefix="${PREFIX}" \
        --arch="${ffmpeg_target}" \
        --target-os=linux \
        --cross-prefix="${cross_prefix}" \
        "${cross_compile[@]}" \
        --enable-shared \
        --disable-static \
        --disable-autodetect \
        --disable-doc \
        --disable-debug \
        --disable-ffplay \
        --enable-gpl \
        --enable-version3 \
        --enable-libaom \
        --enable-libdav1d \
        --enable-libopus \
        --enable-librav1e \
        --enable-libsvtav1 \
        --enable-libvpx \
        --enable-libx264 \
        --enable-libx265 \
        --enable-openssl \
        --enable-protocol=dtls \
        --enable-muxer=whip \
        --pkg-config=pkg-config \
        --pkg-config-flags=--static \
        --extra-cflags="-I${PREFIX}/include" \
        --extra-ldflags="-L${PREFIX}/lib -static-libstdc++ -static-libgcc"
    make ARCH="${ffmpeg_arch}" REVISION="${ffmpeg_version}" -j"${jobs}"
    make ARCH="${ffmpeg_arch}" REVISION="${ffmpeg_version}" install
}

stage() {
    local ffmpeg_version=${1:?ffmpeg version required}
    rm -rf "${PACKAGE_DIR}" "${SOURCE_PACKAGE_DIR}"
    mkdir -p "${PACKAGE_DIR}/bin" "${PACKAGE_DIR}/include" "${PACKAGE_DIR}/lib/pkgconfig" \
        "${PACKAGE_DIR}/share/doc/ffmpeg-webrtc" "${SOURCE_PACKAGE_DIR}/ffmpeg-webrtc/downloads"
    cp -a "${PREFIX}/bin/ffmpeg" "${PREFIX}/bin/ffprobe" "${PACKAGE_DIR}/bin/"
    cp -a "${PREFIX}"/include/libav* "${PREFIX}"/include/libsw* "${PACKAGE_DIR}/include/"
    cp -a "${PREFIX}"/lib/*.so* "${PACKAGE_DIR}/lib/"
    cp -a "${PREFIX}"/lib/pkgconfig/libav*.pc "${PREFIX}"/lib/pkgconfig/libsw*.pc \
        "${PACKAGE_DIR}/lib/pkgconfig/"

    local pc
    for pc in "${PACKAGE_DIR}/lib/pkgconfig/"*.pc; do
        sed -i \
            -e "s|^prefix=.*|prefix=\${pcfiledir}/../..|" \
            -e "s|${PREFIX}|\${prefix}|g" \
            "${pc}"
    done

    local entry name ver dep_dir candidate destination found
    for entry in \
        "ffmpeg:${ffmpeg_version}" \
        "openssl:${OPENSSL_VERSION}" \
        "aom:${AOM_VERSION}" \
        "dav1d:${DAV1D_VERSION}" \
        "opus:${OPUS_VERSION}" \
        "rav1e:${RAV1E_VERSION}" \
        "svt-av1:${SVT_AV1_VERSION}" \
        "vpx:${VPX_VERSION}" \
        "x264:${X264_VERSION}" \
        "x265:${X265_VERSION}"
    do
        name=${entry%%:*}
        ver=${entry#*:}
        dep_dir="${SRC_DIR}/${name}-${ver}"
        [[ -d "${dep_dir}" ]] || { echo "Missing source directory for ${name}: ${dep_dir}" >&2; return 1; }
        found=false
        while IFS= read -r candidate; do
            destination="${PACKAGE_DIR}/share/doc/ffmpeg-webrtc/${name}/${candidate#"${dep_dir}"/}"
            mkdir -p "${destination%/*}"
            cp -L "${candidate}" "${destination}"
            found=true
        done < <(find "${dep_dir}" -maxdepth 2 -type f \( -iname 'COPYING*' -o -iname 'LICENSE*' -o -iname 'NOTICE*' -o -iname 'PATENTS*' \) ! -path '*/share/man/*' | sort)
        [[ ${found} == true ]] || { echo "No license notice found for ${name} in ${dep_dir}" >&2; return 1; }
    done

    cp "${ROOT}/Makefile" "${ROOT}/build.sh" "${ROOT}/ffmpeg-webrtc.yaml" "${SOURCE_PACKAGE_DIR}/ffmpeg-webrtc/"
    printf 'kind\tname\tversion\tpath\n' > "${SOURCE_PACKAGE_DIR}/ffmpeg-webrtc/SOURCES.tsv"
    printf 'prebuilt-recipe\tffmpeg-webrtc\t%s\tffmpeg-webrtc/build.sh\n' "${ffmpeg_version}" \
        >> "${SOURCE_PACKAGE_DIR}/ffmpeg-webrtc/SOURCES.tsv"

    local archive
    for entry in \
        "openssl:${OPENSSL_VERSION}:openssl-${OPENSSL_VERSION}.tar.gz" \
        "aom:${AOM_VERSION}:aom-${AOM_VERSION}.tar.gz" \
        "dav1d:${DAV1D_VERSION}:dav1d-${DAV1D_VERSION}.tar.gz" \
        "opus:${OPUS_VERSION}:opus-${OPUS_VERSION}.tar.gz" \
        "rav1e:${RAV1E_VERSION}:rav1e-${RAV1E_VERSION}.tar.gz" \
        "rav1e-cargo-vendor:${RAV1E_VERSION}:rav1e-${RAV1E_VERSION}-cargo-vendor.tar.gz" \
        "svt-av1:${SVT_AV1_VERSION}:svt-av1-${SVT_AV1_VERSION}.tar.gz" \
        "vpx:${VPX_VERSION}:vpx-${VPX_VERSION}.tar.gz" \
        "x264:${X264_VERSION}:x264-${X264_VERSION}.tar.gz" \
        "x265:${X265_VERSION}:x265-${X265_VERSION}.tar.gz"
    do
        IFS=':' read -r name ver archive <<< "${entry}"
        [[ -s "${DOWNLOAD_DIR}/${archive}" ]] || { echo "Missing source archive: ${DOWNLOAD_DIR}/${archive}" >&2; return 1; }
        tar -tf "${DOWNLOAD_DIR}/${archive}" >/dev/null || { echo "Corrupt source archive: ${DOWNLOAD_DIR}/${archive}" >&2; return 1; }
        cp "${DOWNLOAD_DIR}/${archive}" "${SOURCE_PACKAGE_DIR}/ffmpeg-webrtc/downloads/${archive}"
        printf 'prebuilt-source\t%s\t%s\tffmpeg-webrtc/downloads/%s\n' "${name}" "${ver}" "${archive}" \
            >> "${SOURCE_PACKAGE_DIR}/ffmpeg-webrtc/SOURCES.tsv"
    done
}

case "${1:-}" in
    download)
        download "$2"
        ;;
    build)
        build "$2" "$3" "$4"
        ;;
    stage)
        stage "$2"
        ;;
    *)
        echo "Usage: $0 download VERSION | build ARCH VERSION JOBS | stage VERSION" >&2
        exit 1
        ;;
esac
