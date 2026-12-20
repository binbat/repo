ARCH=amd64
VERSION=0.5.0
RELEASE=1

ifeq ($(ARCH),amd64)
    TARGET := x86_64-unknown-linux-gnu
else ifeq ($(ARCH),arm64)
    TARGET := aarch64-unknown-linux-musl
else
    $(error Unsupported ARCH=$(ARCH). Only Supported Arch: amd64 arm64)
endif

ARCHIVE := rathole-${TARGET}.zip

default: src build package

src:
	wget https://github.com/rathole-org/rathole/releases/download/v${VERSION}/${ARCHIVE}
	mkdir -p src
	bsdtar -xf ${ARCHIVE} -C src
	chmod +x src/rathole

build: src
	NFPM_ARCH=${ARCH} \
	NFPM_VERSION=${VERSION} \
	NFPM_RELEASE=${RELEASE} \
	envsubst < ./rathole.yaml > src/rathole.yaml

package: src build
	nfpm pkg --packager deb --config src/rathole.yaml

clean:
	rm -r src
	rm ${ARCHIVE}
	rm rathole_${VERSION}-${RELEASE}_${ARCH}.deb
