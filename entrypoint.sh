#!/bin/bash
set -e

# --- UID/GID Remapping ---
# Match container user to host UID/GID so volume file permissions work correctly.
if [ -n "$HOST_UID" ] && [ "$HOST_UID" != "$(id -u ybsp-user)" ]; then
    sudo usermod -u "$HOST_UID" ybsp-user 2>/dev/null || true
fi
if [ -n "$HOST_GID" ] && [ "$HOST_GID" != "$(id -g ybsp-user)" ]; then
    sudo groupmod -g "$HOST_GID" ybsp-user 2>/dev/null || true
fi

# Fix ownership on writable directories
sudo chown -R ybsp-user:ybsp-user /workspace /output /yocto/build 2>/dev/null || true

# --- Source Yocto Build Environment ---
# This sets up PATH (for bitbake) and BUILDDIR without changing our working directory.
if [ -f /yocto/poky/oe-init-build-env ]; then
    # Source it in a subshell to capture env, then export into current shell
    eval "$(bash -c 'source /yocto/poky/oe-init-build-env /yocto/build > /dev/null 2>&1 && env')" \
        2>/dev/null || true
fi

# --- Forward signals for clean shutdown ---
trap 'kill -TERM "$PID" 2>/dev/null' TERM INT

# --- Execute command ---
exec "$@"
