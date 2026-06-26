# How It All Works — A Learning Guide

This guide uses the `ybsp` tool as a hands-on framework to teach you Yocto, BSP concepts, and embedded Linux fundamentals. Each section maps directly to what the script does, so you understand *why* each step exists.

---

## Table of Contents

1. [What Is a BSP?](#1-what-is-a-bsp)
2. [What Is Yocto?](#2-what-is-yocto)
3. [Why Docker?](#3-why-docker)
4. [How the Script Works — Step by Step](#4-how-the-script-works--step-by-step)
5. [Yocto Configuration Files Explained](#5-yocto-configuration-files-explained)
6. [The Build Process — What Bitbake Actually Does](#6-the-build-process--what-bitbake-actually-does)
7. [What Comes Out — Build Artifacts](#7-what-comes-out--build-artifacts)
8. [The Embedded Linux Boot Process](#8-the-embedded-linux-boot-process)
9. [Key Concepts Glossary](#9-key-concepts-glossary)
10. [Next Steps for Learning](#10-next-steps-for-learning)

---

## 1. What Is a BSP?

**BSP** stands for **Board Support Package**. It's the collection of software and configuration needed to make Linux run on a specific piece of hardware.

Think of it this way: the Linux kernel is generic — it can run on thousands of different boards. But each board has different:
- **CPU architecture** (ARM, x86, RISC-V)
- **Peripherals** (UART, SPI, I2C, GPIO pins)
- **Memory layout** (where RAM starts, where flash storage is)
- **Boot sequence** (which bootloader, which storage device to boot from)

A BSP bridges this gap. It contains:

```
BSP = Bootloader config + Kernel config + Device Tree + Drivers + Root Filesystem recipe
```

| BSP Component | What It Does | Example |
|--------------|-------------|---------|
| **Bootloader** | First code that runs on power-on; loads the kernel | U-Boot configured for BeagleBone's AM335x SoC |
| **Kernel** | The Linux kernel compiled for your CPU + your drivers enabled | `omap2plus_defconfig` for TI ARM boards |
| **Device Tree** | A data file describing your board's hardware to the kernel | `am335x-boneblack.dtb` |
| **Drivers** | Kernel modules for your board's specific peripherals | Wi-Fi driver, touchscreen driver |
| **Root Filesystem** | The userspace — all programs, libraries, and config files | BusyBox, systemd, your custom apps |

### Why Can't You Just Download a Linux ISO?

Desktop Linux (Ubuntu, Fedora) targets generic x86 PCs. Embedded boards are different:
- They often use ARM/RISC-V CPUs — a standard x86 ISO won't boot
- They have limited storage (maybe 4GB eMMC vs 500GB SSD)
- They need custom drivers for board-specific hardware
- They may need to boot in under 2 seconds
- You want only the software you need (not a full desktop environment)

**This is why you build a custom Linux image — and that's what Yocto does.**

---

## 2. What Is Yocto?

The **Yocto Project** is a build system that creates custom Linux distributions for embedded hardware. It's not a Linux distro itself — it's a *tool for making* Linux distros.

### Core Components

```
Yocto Project
├── Poky           ← Reference distribution (what we clone in the Dockerfile)
│   ├── bitbake    ← The build engine (like 'make' but for entire Linux distros)
│   ├── meta       ← Core recipes (gcc, glibc, busybox, systemd, etc.)
│   ├── meta-poky  ← Poky distro configuration
│   └── meta-yocto-bsp ← Reference BSP layers (QEMU machines)
└── OpenEmbedded   ← The broader community recipe collection
```

### How Yocto Thinks: Recipes, Layers, and Tasks

**Recipes** (`.bb` files) are instructions for building one piece of software:
```bitbake
# A simplified recipe example
SUMMARY = "Hello World application"
LICENSE = "MIT"
SRC_URI = "git://github.com/example/hello.git;branch=main"

# Tasks (executed in order):
# do_fetch    → downloads source code
# do_unpack   → extracts it
# do_patch    → applies patches
# do_configure → runs ./configure or cmake
# do_compile  → runs make
# do_install  → runs make install into a staging area
# do_package  → creates .deb/.rpm/.ipk packages
```

**Layers** are collections of related recipes, organized in directories:
```
meta-raspberrypi/          ← A layer for Raspberry Pi support
├── conf/
│   ├── layer.conf         ← Layer metadata (name, priority, compatibility)
│   └── machine/
│       ├── raspberrypi4-64.conf  ← Machine definition
│       └── raspberrypi3-64.conf
├── recipes-bsp/           ← Bootloader, firmware recipes
├── recipes-kernel/        ← Kernel configuration
└── recipes-graphics/      ← GPU driver recipes
```

**Why layers?** Separation of concerns:
- `meta` (Poky core) — base OS recipes, never modify this
- `meta-ti-bsp` — TI-specific hardware support
- `meta-raspberrypi` — Raspberry Pi hardware support
- `meta-custom` — your own recipes and customizations

You stack layers to compose your final image. The script does this in **Step 3**.

### Releases (Codenames)

Yocto uses codenames for releases, similar to Ubuntu:

| Codename | Version | Status |
|----------|---------|--------|
| Scarthgap | 5.0 | Current LTS |
| Nanbield | 4.3 | Previous stable |
| Kirkstone | 4.0 | Older LTS |

> **Important:** All your layers must use the same branch/release. You can't mix a `scarthgap` Poky with a `kirkstone` BSP layer — they're incompatible.

The script handles this in **Step 2** (release selection) and **Step 5** (cloning layers with the matching branch).

---

## 3. Why Docker?

Yocto has strict host requirements — specific Ubuntu/Fedora versions, exact package lists, locale settings, and it refuses to run as root. The Dockerfile solves all of this:

```dockerfile
FROM ubuntu:22.04                    # Yocto-supported host OS

ENV LANG=en_US.UTF-8                 # Yocto requires UTF-8 locale
RUN locale-gen en_US.UTF-8

RUN apt-get install -y \             # Yocto's exact dependency list
    gawk wget git gcc build-essential chrpath ...

RUN useradd -m ybsp-user             # Yocto refuses to build as root

RUN git clone --depth 1 \            # Pre-clone Poky for faster first run
    https://git.yoctoproject.org/poky /yocto/poky
```

### The Volume Strategy

The `docker-compose.yml` mounts 4 volumes:

```yaml
volumes:
  - ./workspace:/workspace           # Your files (host ↔ container)
  - ./output:/output                 # Build results go here
  - ybsp-downloads:/yocto/downloads  # Named volume: source tarball cache
  - ybsp-sstate:/yocto/sstate-cache  # Named volume: compiled object cache
```

**Why named volumes for caches?** These two caches (`downloads` and `sstate`) can be 20-50 GB each. Using Docker named volumes means:
- They survive `docker compose down` (unlike container filesystems)
- They're shared between rebuilds (second build is 10x faster)
- They don't clutter your project directory

### The Entrypoint Script

`entrypoint.sh` runs before your command:

```bash
# Problem: Files created inside the container are owned by the container's
#          UID (1000). If your host UID is 1001, you can't edit them.
# Solution: Match the container user to your host UID.
sudo usermod -u "$HOST_UID" ybsp-user

# Problem: bitbake requires certain environment variables (PATH, BUILDDIR)
#          that are set by sourcing oe-init-build-env
# Solution: Source it and export the resulting environment
source /yocto/poky/oe-init-build-env /yocto/build
```

---

## 4. How the Script Works — Step by Step

The `ybsp.sh` script is a Bash wizard with 6 steps. Here's what each one does and *why*.

### Step 1: Project Setup (lines ~85-110)

```
What it does:  Creates a project name, checks for existing config
What it sets:  PROJECT_NAME
Yocto concept: None — this is just project bookkeeping
```

The script saves all choices to `workspace/ybsp.conf` — a simple shell variable file. This means you can edit it by hand and re-run with `--build-only`.

### Step 2: Machine & Distro (lines ~114-160)

```
What it does:  Selects target hardware and Yocto release
What it sets:  MACHINE, YOCTO_RELEASE, DISTRO
Yocto concept: MACHINE variable, distro configuration
```

**MACHINE** is the most important Yocto variable. It tells bitbake *which hardware you're building for*. Each machine has a `.conf` file that defines:

```bitbake
# Example: raspberrypi4-64.conf (from meta-raspberrypi layer)
DEFAULTTUNE = "cortexa72"              # CPU type → selects cross-compiler
KERNEL_IMAGETYPE = "Image"             # Kernel binary format
SERIAL_CONSOLES = "115200;ttyS0"       # UART console for debugging
IMAGE_BOOT_FILES = "bootfiles/*"       # Files to put on boot partition
WKS_FILE = "sdimage-raspberrypi.wks"   # Disk partition layout
```

When the script asks you to pick "beaglebone-yocto" vs "raspberrypi4-64", you're selecting which machine conf file Yocto will use — which cascades into the correct CPU toolchain, kernel, bootloader, and partition layout.

**DISTRO** defines the software policy — the "flavor" of Linux:
- `poky` = Yocto's reference distro (sensible defaults)
- You could create `my-distro` with different default packages, init system, etc.

### Step 3: Image & Layers (lines ~164-240)

```
What it does:  Selects base image recipe, output format, init system, extra layers
What it sets:  BASE_IMAGE, IMAGE_FSTYPES, INIT_SYSTEM, EXTRA_LAYERS
Yocto concept: Image recipes, layers, IMAGE_FSTYPES
```

**Base image** is a Yocto recipe that defines what goes into your root filesystem:

| Image | What's Inside | Size |
|-------|-------------|------|
| `core-image-minimal` | Just enough to boot: busybox, init, libc | ~8 MB |
| `core-image-base` | Minimal + hardware support (device managers) | ~30 MB |
| `core-image-full-cmdline` | Full CLI system (bash, coreutils, networking) | ~150 MB |
| `core-image-sato` | GUI with Sato desktop environment | ~300 MB |

**IMAGE_FSTYPES** controls the output format:
- `wic` — a complete disk image with partitions (boot + rootfs). You `dd` this to an SD card.
- `tar.gz` — just the root filesystem as a tarball
- `ext4` — raw filesystem image
- `wic.bmap` — a block map that makes flashing faster (skips empty blocks)

**Init system** — what starts all your services after the kernel boots:
- `systemd` — modern, parallel startup, unit files (`*.service`)
- `sysvinit` — traditional, sequential startup, shell scripts (`/etc/init.d/S99myapp`)

### Step 4: Customization (lines ~244-275)

```
What it does:  Adds extra packages to the image
What it sets:  EXTRA_PACKAGES
Yocto concept: IMAGE_INSTALL variable
```

This maps to Yocto's `IMAGE_INSTALL:append` variable. When you type `openssh nano htop`, the script generates:

```bitbake
IMAGE_INSTALL:append = " openssh nano htop"
```

> **Note the leading space!** Yocto's `:append` operator does a string concatenation without adding a space. Forgetting the space is one of the most common Yocto bugs.

### Step 5: Build (lines ~279-405)

This is the big one. The script does four things:

#### 5a. Clone Extra Layers

```bash
git clone -b "$YOCTO_RELEASE" --depth 1 "$layer_url" "$layer_path"
```

- `--depth 1` = shallow clone (saves disk space, only gets latest commit)
- `-b "$YOCTO_RELEASE"` = clones the matching branch (e.g., `scarthgap`)

If the release branch doesn't exist, it falls back to `master`.

#### 5b. Generate `local.conf`

Uses `sed` to fill in the template:
```bash
sed -e "s|@@MACHINE@@|${MACHINE}|g" \
    -e "s|@@DISTRO@@|${DISTRO}|g" \
    ...
    templates/local.conf.template > build/conf/local.conf
```

#### 5c. Generate `bblayers.conf`

Finds all `layer.conf` files in cloned layers and adds their paths:
```bash
find "$layer_path" -name "layer.conf" -path "*/conf/layer.conf"
```

A single git repo (like `meta-ti`) often contains multiple sub-layers:
```
meta-ti/
├── meta-ti-bsp/conf/layer.conf     ← BSP layer
└── meta-ti-extras/conf/layer.conf  ← Extra recipes layer
```

The script discovers all of them automatically.

#### 5d. Run Bitbake

```bash
source /yocto/poky/oe-init-build-env /yocto/build
bitbake "$BASE_IMAGE"
```

`source oe-init-build-env` sets up `PATH` (so `bitbake` is found) and `BUILDDIR`. Then `bitbake core-image-base` kicks off the full build — typically 2000+ tasks.

### Step 6: Output (lines ~409-470)

```
What it does:  Copies artifacts from Yocto's deploy directory to /output
Yocto concept: DEPLOY_DIR_IMAGE
```

Yocto puts finished artifacts in a predictable location:
```
/yocto/build/tmp/deploy/images/<MACHINE>/
├── core-image-base-beaglebone-yocto.wic.gz    ← Flashable disk image
├── zImage                                       ← Kernel binary
├── am335x-boneblack.dtb                        ← Device tree blob
├── u-boot.img                                   ← Bootloader
├── MLO                                          ← First-stage bootloader (SPL)
└── modules-beaglebone-yocto.tgz                ← Kernel modules
```

---

## 5. Yocto Configuration Files Explained

The script generates two critical files. Here's every line explained:

### `local.conf` — Your Build Settings

```bitbake
# What hardware are we building for?
MACHINE = "beaglebone-yocto"

# What distro policy? (poky = Yocto's reference)
DISTRO = "poky"

# Build parallelism — more threads = faster build
BB_NUMBER_THREADS = "8"     # Bitbake tasks in parallel
PARALLEL_MAKE = "-j 8"      # Make jobs per recipe (passed to gcc)

# Where to store downloaded source tarballs
DL_DIR = "/yocto/downloads"

# Where to store precompiled build artifacts for reuse
SSTATE_DIR = "/yocto/sstate-cache"

# Where to put the entire build working directory (~50-100GB!)
TMPDIR = "/yocto/build/tmp"

# Output image formats
IMAGE_FSTYPES = "wic wic.bmap"

# Extra features: debug-tweaks allows root login without password
EXTRA_IMAGE_FEATURES ?= "debug-tweaks ssh-server-openssh"

# Extra packages to install
IMAGE_INSTALL:append = " nano htop"

# Init system selection
INIT_MANAGER = "systemd"
```

### `bblayers.conf` — Which Layers to Use

```bitbake
BBLAYERS ?= " \
    /yocto/poky/meta \                    # Core OE recipes (gcc, glibc, etc.)
    /yocto/poky/meta-poky \               # Poky distro config
    /yocto/poky/meta-yocto-bsp \          # QEMU machine definitions
    /yocto/layers/meta-ti/meta-ti-bsp \   # TI BSP (BeagleBone support)
"
```

**Layer order matters:** Later layers override earlier ones. If two layers provide a recipe with the same name, the one with higher priority (set in `layer.conf`) wins.

---

## 6. The Build Process — What Bitbake Actually Does

When the script runs `bitbake core-image-base`, here's what happens:

```
Phase 1: Parse
  └─ Read all .bb recipes from all layers
  └─ Build a dependency graph (recipe A needs B which needs C...)
  └─ Can be 10,000+ recipes parsed

Phase 2: Fetch
  └─ Download source code for every needed package
  └─ Sources: git repos, tarballs from mirrors, local files
  └─ Saved to DL_DIR for reuse

Phase 3: Build (per recipe, in dependency order)
  ┌─ do_unpack     → Extract source code
  ├─ do_patch      → Apply patches
  ├─ do_configure  → Run ./configure, cmake, etc.
  ├─ do_compile    → Cross-compile with the target toolchain
  ├─ do_install    → Install files to a staging area
  └─ do_package    → Create .ipk/.deb/.rpm packages

Phase 4: Image Assembly
  ┌─ do_rootfs     → Combine all packages into a root filesystem
  ├─ do_image      → Create filesystem image (ext4, squashfs)
  └─ do_image_wic  → Create partitioned disk image (boot + rootfs)
```

### The Shared State Cache (sstate)

Every completed task's output is hashed and cached in `SSTATE_DIR`. On the next build:
- Bitbake checks: "Has anything changed for this recipe?"
- If not → restore from cache (seconds instead of minutes)
- If yes → rebuild only that recipe and its dependents

**This is why the first build takes hours but rebuilds take minutes.** The script preserves this cache via Docker named volumes.

### Cross-Compilation

Your host is probably x86-64, but your target might be ARM. Yocto builds a *cross-toolchain* first:
```
Host (x86-64) runs: arm-poky-linux-gnueabi-gcc
                     ↓ produces
Target (ARM) binary: /usr/bin/myapp
```

This all happens automatically — Yocto builds the cross-compiler, sysroot, and all libraries from source.

---

## 7. What Comes Out — Build Artifacts

### WIC Image (the main output)

A `.wic` file is a complete disk image with partition table:

```
┌──────────────────────────────────────────────────┐
│  MBR / Partition Table                           │
├──────────────┬───────────────────────────────────┤
│ Partition 1  │ Partition 2                       │
│ (boot, FAT)  │ (rootfs, ext4)                   │
│              │                                   │
│ - MLO        │ - /bin, /etc, /lib, /usr          │
│ - u-boot.img │ - /home, /var, /tmp               │
│ - zImage     │ - your custom apps                │
│ - *.dtb      │ - kernel modules (/lib/modules/)  │
└──────────────┴───────────────────────────────────┘
```

**To flash it:**
```bash
# Decompress and write directly to SD card
zcat core-image-base-beaglebone.wic.gz | sudo dd of=/dev/sdX bs=4M status=progress

# Or use bmaptool (faster — skips empty blocks)
sudo bmaptool copy core-image-base-beaglebone.wic.gz /dev/sdX
```

### Other Artifacts

| File | Purpose |
|------|---------|
| `zImage` / `Image` | Kernel binary (compressed) |
| `*.dtb` | Device Tree Blob — hardware description |
| `u-boot.img` | Bootloader binary |
| `MLO` / `SPL` | First-stage bootloader (loads U-Boot) |
| `modules-*.tgz` | Kernel modules archive |
| `*.tar.gz` | Root filesystem as a tarball |

---

## 8. The Embedded Linux Boot Process

Understanding this helps you debug boot problems:

```
Power On
  │
  ▼
┌─────────────────────────────┐
│ 1. ROM Bootloader (in SoC)  │  Fixed in silicon. Loads SPL from
│                             │  SD card / eMMC / NAND / network
└──────────┬──────────────────┘
           ▼
┌─────────────────────────────┐
│ 2. SPL / MLO               │  Tiny bootloader. Initializes RAM.
│    (Secondary Program       │  Loads U-Boot from storage.
│     Loader)                 │
└──────────┬──────────────────┘
           ▼
┌─────────────────────────────┐
│ 3. U-Boot                  │  Full bootloader. Sets up hardware,
│                             │  loads kernel + device tree into RAM,
│                             │  passes boot arguments, jumps to kernel.
└──────────┬──────────────────┘
           ▼
┌─────────────────────────────┐
│ 4. Linux Kernel             │  Decompresses, initializes drivers,
│                             │  mounts root filesystem, starts init.
└──────────┬──────────────────┘
           ▼
┌─────────────────────────────┐
│ 5. Init System              │  systemd or sysvinit
│    (PID 1)                  │  Starts all services and daemons.
└──────────┬──────────────────┘
           ▼
┌─────────────────────────────┐
│ 6. Userspace                │  Login prompt, your applications,
│                             │  network services, etc.
└─────────────────────────────┘
```

The BSP you build with this tool produces components for stages 2-6.

---

## 9. Key Concepts Glossary

| Term | Definition |
|------|-----------|
| **Bitbake** | Yocto's build engine. Reads recipes, resolves dependencies, executes tasks. Like `make` for entire Linux systems. |
| **Recipe** (`.bb`) | Instructions for building one software package. Contains source URL, build steps, install steps. |
| **Layer** (`meta-*`) | A directory of related recipes. Layers are stacked — later layers can override earlier ones. |
| **Machine** | A Yocto configuration defining target hardware: CPU arch, bootloader, kernel, peripherals. |
| **Distro** | A Yocto configuration defining software policy: init system, package format, default features. |
| **Image** | A recipe that defines the final root filesystem — which packages to include. |
| **Device Tree** | A data structure describing hardware (buses, peripherals, memory map) passed to the kernel at boot. |
| **Cross-compilation** | Compiling code on one architecture (x86 host) to run on another (ARM target). |
| **sstate** | Shared State cache — precompiled task outputs, enabling incremental builds. |
| **`DL_DIR`** | Download directory — where Yocto stores fetched source tarballs. |
| **`TMPDIR`** | Yocto's working directory — contains all intermediate build files (50-100 GB). |
| **`IMAGE_INSTALL`** | Variable listing packages to include in the root filesystem image. |
| **`:append`** | Yocto operator that adds text to a variable. Replaces old `_append` syntax. |
| **WIC** | Wic Image Creator — Yocto tool for creating partitioned disk images. |
| **WKS** | Wic Kickstart file — describes disk partition layout (sizes, types, contents). |
| **SDK** | Software Development Kit — a cross-toolchain you install on your host for app development without rebuilding everything. |
| **`PACKAGECONFIG`** | Per-recipe feature flags. Example: build `curl` with or without SSL support. |

---

## 10. Next Steps for Learning

### Hands-On Exercises (Ordered by Difficulty)

1. **Build a QEMU image** — Run the wizard, pick `qemux86-64`, build `core-image-minimal`. Boot it with `runqemu qemux86-64 nographic`.

2. **Add a package** — Rebuild with `nano` added as an extra package. Verify it's in the image.

3. **Explore the build directory** — After a build, look at:
   ```
   /yocto/build/tmp/deploy/images/     ← Final artifacts
   /yocto/build/tmp/work/              ← Per-recipe work dirs
   /yocto/build/conf/                  ← Your configs
   ```

4. **Write a recipe** — Create a `meta-custom` layer with a "Hello World" C program recipe. Add it to `bblayers.conf` and `IMAGE_INSTALL`.

5. **Customize the kernel** — Run `bitbake virtual/kernel -c menuconfig` to open the kernel config GUI. Enable/disable a driver. Rebuild.

6. **Build for real hardware** — Get a Raspberry Pi or BeagleBone. Build a WIC image, flash it to an SD card, and boot.

### Essential Documentation

| Resource | URL |
|----------|-----|
| Yocto Quick Build (start here) | https://docs.yoctoproject.org/brief-yoctoprojectqs/ |
| Yocto Overview Manual | https://docs.yoctoproject.org/overview-manual/ |
| BSP Developer's Guide | https://docs.yoctoproject.org/bsp-guide/ |
| Bitbake User Manual | https://docs.yoctoproject.org/bitbake/ |
| Variable Glossary | https://docs.yoctoproject.org/ref-manual/variables.html |
| OE Layer Index (find layers) | https://layers.openembedded.org/ |

### Recommended Book

**"Embedded Linux Systems with the Yocto Project"** by Rudolf Streif — covers everything from basic builds to custom BSP creation.
