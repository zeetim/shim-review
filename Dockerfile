FROM debian:trixie-slim@sha256:020c0d20b9880058cbe785a9db107156c3c75c2ac944a6aa7ab59f2add76a7bd

ARG SHIM_VERSION="16.1"
ARG SHIM_SHA256_CHECKSUM="46319cd228d8f2c06c744241c0f342412329a7c630436fce7f82cf6936b1d603"
ARG SHIM_BUILD_OPTIONS="DISABLE_FALLBACK=1 DISABLE_MOK=1 POST_PROCESS_PE_FLAGS=-n MOK_POLICY=MOK_POLICY_REQUIRE_NX"
# Debian snapshot timestamp: pins EVERY apt package (toolchain included) to a
# fixed point in time so the shim binary is byte-for-byte reproducible.
ARG DEBIAN_SNAPSHOT="20260728T000000Z"
ENV SHIM_IMAGE="shimx64.efi"
ENV BUILD_DIR="/build"

ENV DEBIAN_FRONTEND=noninteractive
# Fix the build timestamp so the PE header (and shim's version string) are
# deterministic. Without this, the linker stamps the current time into the PE
# TimeDateStamp and every build differs. Value = 2025-08-20 00:00:00 UTC.
ENV SOURCE_DATE_EPOCH=1755648000

# Freeze the package repository to a fixed Debian snapshot so the toolchain
# (gcc, binutils, make, ...) cannot drift between builds.
RUN rm -f /etc/apt/sources.list /etc/apt/sources.list.d/*
RUN echo "deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/${DEBIAN_SNAPSHOT} trixie main" > /etc/apt/sources.list

RUN apt update -y
# Pinned toolchain versions (as present in the snapshot above)
RUN apt install -y --no-install-recommends \
	ca-certificates libc6-dev \
	tar bzip2=1.0.8-6 wget=1.25.0-2 \
	gcc=4:14.2.0-1 make=4.4.1-2 binutils=2.44-3 \
	quilt=0.68-1 git=1:2.47.3-0+deb13u1

RUN mkdir -p ${BUILD_DIR}
WORKDIR ${BUILD_DIR}

RUN wget https://github.com/rhboot/shim/releases/download/${SHIM_VERSION}/shim-${SHIM_VERSION}.tar.bz2
RUN echo "${SHIM_SHA256_CHECKSUM}  shim-${SHIM_VERSION}.tar.bz2" | sha256sum -c -
RUN tar xf shim-${SHIM_VERSION}.tar.bz2

# Use the shim-patches and vendor cert from THIS repo (the build context) rather
# than re-cloning a tagged copy from GitHub. This removes the tag chicken-and-egg
# (no need to push a tag before pointing the Dockerfile at it) and makes
# `docker build .` always build the exact tree it is run from.
COPY shim-patches ${BUILD_DIR}/shim-review/shim-patches
COPY zeetim-uefi-ca.cer ${BUILD_DIR}/shim-review/zeetim-uefi-ca.cer

WORKDIR ${BUILD_DIR}/shim-${SHIM_VERSION}

RUN echo shim.zeetim,1,Zeetim,shim,${SHIM_VERSION},mail:contact@zeetim.com >> data/sbat.csv

RUN QUILT_PATCHES=../shim-review/shim-patches quilt push -a

RUN make VENDOR_CERT_FILE=../shim-review/zeetim-uefi-ca.cer ${SHIM_BUILD_OPTIONS}

RUN cp shimx64.efi ${BUILD_DIR}/${SHIM_IMAGE}
WORKDIR ${BUILD_DIR}

RUN objcopy --dump-section .sbat=/dev/stdout ${SHIM_IMAGE}
RUN objdump -x ${SHIM_IMAGE} | grep -E 'SectionAlignment|DllCharacteristics'
RUN sha256sum ${SHIM_IMAGE}
