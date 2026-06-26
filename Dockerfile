FROM ubuntu:22.04

ARG YOCTO_RELEASE=scarthgap

# Yocto requires a UTF-8 locale
ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

# Install Yocto build dependencies + whiptail for the TUI menus
# Reference: https://docs.yoctoproject.org/ref-manual/system-requirements.html
RUN apt-get update && apt-get install -y --no-install-recommends \
    gawk wget git diffstat unzip texinfo gcc build-essential \
    chrpath socat cpio python3 python3-pip python3-pexpect \
    xz-utils debianutils iputils-ping python3-git python3-jinja2 \
    python3-subunit zstd liblz4-tool file locales libacl1 \
    whiptail sudo lsb-release ca-certificates \
    && locale-gen en_US.UTF-8 \
    && rm -rf /var/lib/apt/lists/*

# Yocto refuses to run as root — create a build user
RUN useradd -m -s /bin/bash ybsp-user \
    && echo "ybsp-user ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers

# Clone Poky (shallow) — baked into the image for faster first-run
RUN git clone -b ${YOCTO_RELEASE} --depth 1 \
    https://git.yoctoproject.org/poky /yocto/poky \
    && chown -R ybsp-user:ybsp-user /yocto

# Copy tool files
COPY --chown=ybsp-user:ybsp-user ybsp.sh /ybsp/ybsp.sh
COPY --chown=ybsp-user:ybsp-user entrypoint.sh /ybsp/entrypoint.sh
COPY --chown=ybsp-user:ybsp-user templates/ /ybsp/templates/

RUN chmod +x /ybsp/ybsp.sh /ybsp/entrypoint.sh

# Create mount points
RUN mkdir -p /workspace /output /yocto/downloads /yocto/sstate-cache /yocto/build \
    && chown -R ybsp-user:ybsp-user /workspace /output /yocto

WORKDIR /yocto
USER ybsp-user

ENTRYPOINT ["/ybsp/entrypoint.sh"]
CMD ["bash"]
