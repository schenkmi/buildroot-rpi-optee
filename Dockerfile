
# syntax=docker/dockerfile:1

FROM debian:trixie-slim

ENV DEBIAN_FRONTEND=noninteractive

ARG GIT_NAME="John Example"
ARG GIT_EMAIL="john@example.org"

WORKDIR /build

# Enable 32-bit compatibility for legacy embedded tools
RUN dpkg --add-architecture i386

# Buildroot + embedded development dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    # Buildroot mandatory dependencies
    build-essential \
    bc \
    binutils \
    bzip2 \
    cpio \
    diffutils \
    file \
    findutils \
    gawk \
    gzip \
    make \
    patch \
    perl \
    rsync \
    sed \
    tar \
    unzip \
    wget \
    which \
    \
    # Development and configuration
    autoconf \
    automake \
    bison \
    flex \
    git \
    nano \
    cscope \
    curl \
    libncurses-dev \
    libssl-dev \
    libelf-dev \
    libattr1-dev \
    libcap-dev \
    libfdt-dev \
    libftdi-dev \
    libglib2.0-dev \
    libhidapi-dev \
    libpixman-1-dev \
    libtool \
    uuid-dev \
    zlib1g-dev \
    \
    # Embedded / firmware tools
    adb \
    fastboot \
    device-tree-compiler \
    gdisk \
    iasl \
    mtools \
    netcat-openbsd \
    xz-utils \
    \
    # Python 3 tools
    python3 \
    python3-cryptography \
    python3-pycryptodome \
    python3-serial \
    python3-wand \
    \
    # Legacy 32-bit runtime compatibility
    libc6:i386 \
    libstdc++6:i386 \
    zlib1g:i386 \
    \
    && rm -rf /var/lib/apt/lists/*

# Git configuration
RUN git config --global user.name "${GIT_NAME}" && \
    git config --global user.email "${GIT_EMAIL}"

CMD ["/bin/bash"]
