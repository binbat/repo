ARCH=amd64
VERSION=2.6.4
RELEASE=1

ifeq ($(ARCH),amd64)
    TARGET := x86_64
else ifeq ($(ARCH),arm64)
    TARGET := aarch64
else
    $(error ❌ Unsupported ARCH=$(ARCH). Only Supported Arch: amd64 arm64)
endif

default: src build package

src:
	wget https://github.com/EasyTier/EasyTier/releases/download/v${VERSION}/easytier-linux-${TARGET}-v${VERSION}.zip
	mkdir -p src
	unzip -j easytier-linux-${TARGET}-v${VERSION}.zip -d src

build: src
	NFPM_ARCH=${ARCH} \
	NFPM_VERSION=${VERSION} \
	NFPM_RELEASE=${RELEASE} \
	envsubst < ./easytier.yaml > src/easytier.yaml

package: src build
	nfpm pkg --packager deb --config src/easytier.yaml

clean:
	rm -r src
	rm easytier-linux-${TARGET}-v${VERSION}.zip
	rm easytier_${VERSION}-${RELEASE}_${ARCH}.deb

