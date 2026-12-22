ARCH=amd64
VERSION=8.1.2
RELEASE=2

JOBS=$(shell nproc)

ifeq ($(filter $(ARCH),amd64 arm64),)
    $(error Unsupported ARCH=$(ARCH). Only Supported Arch: amd64 arm64)
endif

default: src build package

src:
	bash ./build.sh download ${VERSION}

build: src
	bash ./build.sh build ${ARCH} ${VERSION} ${JOBS}
	bash ./build.sh stage ${VERSION}
	NFPM_ARCH=${ARCH} \
	NFPM_VERSION=${VERSION} \
	NFPM_RELEASE=${RELEASE} \
	envsubst < ./ffmpeg-webrtc.yaml > src/ffmpeg-webrtc.yaml

package: src build
	nfpm pkg --packager deb --config src/ffmpeg-webrtc.yaml --target ffmpeg-webrtc_${VERSION}-${RELEASE}_${ARCH}.deb
	tar -czf ffmpeg-webrtc_${VERSION}-${RELEASE}_${ARCH}.tar.gz -C src/package .
	tar -czf ffmpeg-webrtc_${VERSION}-${RELEASE}_${ARCH}-sources.tar.gz -C src/source-package .

clean:
	rm -rf download src
	rm -f ffmpeg-webrtc_${VERSION}-${RELEASE}_${ARCH}.deb ffmpeg-webrtc_${VERSION}-${RELEASE}_${ARCH}.tar.gz ffmpeg-webrtc_${VERSION}-${RELEASE}_${ARCH}-sources.tar.gz
