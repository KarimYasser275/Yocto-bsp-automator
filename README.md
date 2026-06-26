# ybsp — Yocto BSP Automator

A simple, containerized tool that guides you through building a custom Yocto BSP image. No Yocto expertise required.

## What It Does

`ybsp` walks you through 6 steps to produce a flashable Linux image for your target board:

1. **Project Setup** — Name your project, create a workspace
2. **Machine & Distro** — Pick your target board and Yocto release
3. **Image & Layers** — Choose a base image, add extra meta-layers
4. **Customization** — Add packages, kernel patches, init scripts *(optional)*
5. **Build** — Generate configs and run `bitbake`
6. **Output** — View artifacts and get flash instructions

Everything runs inside a Docker container — your host only needs Docker.

## Prerequisites

| Requirement | Minimum |
|------------|---------|
| Docker Engine | 20.10+ |
| Docker Compose | v2.0+ |
| Host OS | Linux (recommended), macOS/Windows via Docker Desktop |
| Free Disk Space | 100 GB (Yocto builds are large) |
| RAM | 8 GB minimum, 16+ GB recommended |

## Quickstart

```bash
# 1. Clone this repo
git clone https://github.com/your-user/yocto-bsp-automator.git
cd yocto-bsp-automator

# 2. Start the container
docker compose up -d

# 3. Attach to the interactive wizard
docker compose exec ybsp /ybsp/ybsp.sh

# 4. Follow the on-screen prompts
```

Build artifacts appear in `./output/` on your host when done.

## Project Structure

```
.
├── README.md                 # This file
├── Dockerfile                # Container with all Yocto build dependencies
├── docker-compose.yml        # Container orchestration
├── entrypoint.sh             # Container startup (UID fix, env setup)
├── ybsp.sh                   # Main interactive wizard script
└── templates/
    ├── local.conf.template       # Yocto local.conf template
    └── bblayers.conf.template    # Yocto bblayers.conf template
```

## Volumes

| Host Path | Container Path | Purpose |
|-----------|---------------|---------|
| `./workspace/` | `/workspace` | Your project files, custom layers, patches |
| `./output/` | `/output` | Build artifacts (images, SDK, etc.) |
| `ybsp-downloads` (named) | `/yocto/downloads` | Source tarball cache (persists across rebuilds) |
| `ybsp-sstate` (named) | `/yocto/sstate-cache` | Shared state cache (makes rebuilds fast) |

## Supported Targets

The tool ships with presets for common boards, but you can specify any machine that has a Yocto BSP layer:

- **BeagleBone Black** — `beaglebone-yocto` (meta-ti-bsp)
- **Raspberry Pi 4** — `raspberrypi4-64` (meta-raspberrypi)
- **Raspberry Pi 3** — `raspberrypi3-64` (meta-raspberrypi)
- **Intel/x86-64 (QEMU)** — `qemux86-64` (built-in, great for testing)
- **ARM64 (QEMU)** — `qemuarm64` (built-in, great for testing)
- **Custom** — provide your own machine name + BSP layer URL

## Configuration

After running the wizard, your choices are saved to `workspace/ybsp.conf`. You can edit this file directly and re-run the build step:

```bash
docker compose exec ybsp /ybsp/ybsp.sh --build-only
```

## Tips

- **First build takes 1–4 hours** depending on your hardware. Subsequent builds use the shared state cache and finish in minutes.
- **Use QEMU targets for testing** (`qemux86-64` or `qemuarm64`) — no hardware needed.
- **Pre-populate downloads**: If you're offline, populate `./downloads/` with source tarballs from a previous build.
- **Drop to shell**: You can always `docker compose exec ybsp bash` to get a raw shell inside the container for manual `bitbake` work.

## License

MIT
