FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash ca-certificates curl git make bc bison flex libssl-dev \
    gcc g++ libelf-dev zlib1g-dev perl rsync bzip2 tar patch \
    python3 python3-pip python3-pyelftools \
    lz4 cpio device-tree-compiler dwarves file xxd gzip xz-utils \
    gcc-aarch64-linux-gnu binutils-aarch64-linux-gnu libc6-dev-arm64-cross \
    qemu-user qemu-user-static e2fsprogs erofs-utils android-sdk-libsparse-utils systemd \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /work
