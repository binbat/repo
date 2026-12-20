FROM rust:1.92.0-slim-bookworm AS build

ARG ARCH
ARG TARGET
ARG GNU_TARGET
ARG CROSS_TOOLS

RUN if [ "${ARCH}" != "$(dpkg --print-architecture)" ]; then dpkg --add-architecture "${ARCH}"; fi \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential \
        ca-certificates \
        clang \
        cmake \
        git \
        libgstreamer1.0-dev:${ARCH} \
        libgstreamer-plugins-base1.0-dev:${ARCH} \
        libgstreamer-plugins-bad1.0-dev:${ARCH} \
        pkg-config \
        ${CROSS_TOOLS} \
    && rm -rf /var/lib/apt/lists/*

RUN rustup target add "${TARGET}"

ENV TARGET_CC=${GNU_TARGET}-gcc \
    TARGET_CXX=${GNU_TARGET}-g++ \
    TARGET_AR=${GNU_TARGET}-ar \
    PKG_CONFIG_ALLOW_CROSS=1 \
    PKG_CONFIG_PATH=/usr/lib/${GNU_TARGET}/pkgconfig \
    CARGO_PROFILE_RELEASE_DEBUG=0 \
    CARGO_PROFILE_RELEASE_STRIP=symbols

WORKDIR /build
COPY . .

RUN mkdir -p .cargo \
    && printf '[target.%s]\nlinker = "%s-gcc"\n' "${TARGET}" "${GNU_TARGET}" > .cargo/config.toml \
    && cargo build --locked --release --target "${TARGET}" \
        --package gst-plugin-webrtc \
        --package gst-plugin-rtp \
    && mkdir -p /output \
    && cp "target/${TARGET}/release/libgstrswebrtc.so" "target/${TARGET}/release/libgstrsrtp.so" /output/

FROM scratch
COPY --from=build /output/ /
