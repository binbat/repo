ARCH=amd64
VERSION=0.15.4
GSTREAMER_VERSION=1.28.10
RELEASE=1
IMAGE=gst-plugin-webrtc-build:${VERSION}-${ARCH}

ifeq ($(ARCH),amd64)
    TARGET := x86_64-unknown-linux-gnu
    GNU_TARGET := x86_64-linux-gnu
    CROSS_TOOLS :=
else ifeq ($(ARCH),arm64)
    TARGET := aarch64-unknown-linux-gnu
    GNU_TARGET := aarch64-linux-gnu
    CROSS_TOOLS := gcc-aarch64-linux-gnu g++-aarch64-linux-gnu binutils-aarch64-linux-gnu
else
    $(error ❌ Unsupported ARCH=$(ARCH). Only Supported Arch: amd64 arm64)
endif

default: src build package

src:
	wget https://github.com/GStreamer/gst-plugins-rs/archive/refs/tags/gstreamer-${GSTREAMER_VERSION}.tar.gz
	mkdir -p src
	tar -xf gstreamer-${GSTREAMER_VERSION}.tar.gz -C src --strip-components=1

build: src
	mkdir -p out
	docker build \
		--build-arg ARCH=${ARCH} \
		--build-arg TARGET=${TARGET} \
		--build-arg GNU_TARGET=${GNU_TARGET} \
		--build-arg CROSS_TOOLS="${CROSS_TOOLS}" \
		--tag ${IMAGE} \
		--file Dockerfile \
		src
	@container=$$(docker create ${IMAGE} /); \
	trap 'docker rm $$container > /dev/null' EXIT; \
	docker cp $$container:/libgstrswebrtc.so out/; \
	docker cp $$container:/libgstrsrtp.so out/

build-config: src
	mkdir -p out
	NFPM_ARCH=${ARCH} \
	NFPM_VERSION=${VERSION} \
	NFPM_RELEASE=${RELEASE} \
	NFPM_LIBDIR=${GNU_TARGET} \
	envsubst < ./gst-plugin-webrtc.yaml > out/gst-plugin-webrtc.yaml
	NFPM_ARCH=${ARCH} \
	NFPM_VERSION=${VERSION} \
	NFPM_RELEASE=${RELEASE} \
	NFPM_LIBDIR=${GNU_TARGET} \
	envsubst < ./gst-plugin-rtp.yaml > out/gst-plugin-rtp.yaml

package: src build build-config
	nfpm pkg --packager deb --config out/gst-plugin-webrtc.yaml
	nfpm pkg --packager deb --config out/gst-plugin-rtp.yaml

clean:
	rm -r src out
	rm gstreamer-${GSTREAMER_VERSION}.tar.gz
	rm gst-plugin-webrtc_${VERSION}-${RELEASE}_${ARCH}.deb
	rm gst-plugin-rtp_${VERSION}-${RELEASE}_${ARCH}.deb
