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
11. [Creating a Custom Layer](#11-creating-a-custom-layer)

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

---

## 11. Creating a Custom Layer

This section walks you through creating your own Yocto layer from scratch — the correct way to add custom applications, services, and configuration to your image. Everything you customize should live in your own layer, never in Poky core or third-party BSP layers.

### Why a Custom Layer?

You should **never modify** Poky or vendor layers directly. If you do:
- You can't cleanly update them (`git pull` creates merge conflicts)
- You lose track of what you've changed
- Your changes can't be shared or version-controlled independently

Instead, you create a **custom layer** (e.g., `meta-myproject`) where all your modifications live. This layer can:
- Add new software (your own applications and scripts)
- Modify existing recipes (add patches, change config options)
- Define custom images
- Add systemd services, config files, and init scripts

### Layer Directory Structure

A minimal layer looks like this:

```
meta-myproject/
├── conf/
│   └── layer.conf                     ← Required: layer metadata
├── recipes-apps/
│   └── hello-world/
│       ├── hello-world_1.0.bb         ← Recipe for your app
│       └── files/
│           └── hello-world.c          ← Source code
├── recipes-core/
│   └── images/
│       └── my-custom-image.bb         ← Custom image recipe
└── README.md                          ← Documentation (optional but good practice)
```

Conventions:
- Layer name starts with `meta-`
- Recipes are grouped under `recipes-<category>/` directories
- Source files, patches, and config files go in a `files/` subdirectory next to the recipe

### Step-by-Step: Creating the Layer

#### Step 1: Create the Directory Skeleton

```bash
# If you're inside the ybsp Docker container:
mkdir -p /yocto/layers/meta-myproject/conf
mkdir -p /yocto/layers/meta-myproject/recipes-apps/hello-world/files
mkdir -p /yocto/layers/meta-myproject/recipes-core/images
```

Or if you prefer to create it in your workspace and let the volume mapping handle it:
```bash
mkdir -p workspace/layers/meta-myproject/conf
mkdir -p workspace/layers/meta-myproject/recipes-apps/hello-world/files
mkdir -p workspace/layers/meta-myproject/recipes-core/images
```

#### Step 2: Write `layer.conf`

This is the **only required file** — it tells Bitbake your layer exists and how to find your recipes.

Create `meta-myproject/conf/layer.conf`:

```bitbake
# Layer configuration for meta-myproject

# Where to find recipes — searches all recipes-*/ directories recursively
BBPATH .= ":${LAYERDIR}"
BBFILES += "${LAYERDIR}/recipes-*/*/*.bb ${LAYERDIR}/recipes-*/*/*.bbappend"

# Unique identifier for this layer (used in BBFILE_COLLECTIONS)
BBFILE_COLLECTIONS += "myproject"

# Map collection name to the file patterns above
BBFILE_PATTERN_myproject = "^${LAYERDIR}/"

# Priority: higher number = higher priority when recipes conflict
# Core meta = 5, BSP layers = 6-7, your layer should be higher
BBFILE_PRIORITY_myproject = "8"

# Which Yocto releases this layer is compatible with
LAYERCOMPAT_myproject = "scarthgap nanbield kirkstone"

# Dependencies: which other layers must be present for this layer to work
LAYERDEPENDS_myproject = "core"

# Layer version (increment when making significant changes)
LAYERSERIES_COMPAT_myproject = "scarthgap"
```

**Key fields explained:**

| Field | What It Does |
|-------|--------------|
| `BBPATH` | Adds this layer's root to Bitbake's search path |
| `BBFILES` | Glob patterns telling Bitbake where your `.bb` and `.bbappend` files live |
| `BBFILE_COLLECTIONS` | Registers a unique name for your layer |
| `BBFILE_PRIORITY_*` | Tie-breaker when two layers provide the same recipe. Higher wins. |
| `LAYERCOMPAT_*` | Declares which Yocto releases your layer supports |
| `LAYERDEPENDS_*` | Lists layers that must be loaded before yours |

> **Common mistake:** The collection name (here `myproject`) must be consistent across all `BBFILE_*` and `LAYER*` variables. A typo in one of them will silently break your layer.

#### Step 3: Write a Recipe — Hello World Application

Create `meta-myproject/recipes-apps/hello-world/files/hello-world.c`:

```c
#include <stdio.h>

int main(void) {
    printf("Hello from my custom Yocto layer!\n");
    return 0;
}
```

Create `meta-myproject/recipes-apps/hello-world/hello-world_1.0.bb`:

```bitbake
# Recipe for the hello-world application

SUMMARY = "Hello World custom application"
DESCRIPTION = "A simple C program to verify the custom layer is working"

# Every recipe MUST declare a license
LICENSE = "MIT"
# Checksum of the license file — use CLOSED for proprietary code during development
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

# Where to find source files — file:// means "look in the files/ directory"
SRC_URI = "file://hello-world.c"

# Source directory — where the fetched files land
S = "${WORKDIR}"

# Compile step: cross-compile our C file
# ${CC} is the cross-compiler (e.g., arm-poky-linux-gnueabi-gcc)
# ${CFLAGS} and ${LDFLAGS} are set by Yocto for the target architecture
do_compile() {
    ${CC} ${CFLAGS} ${LDFLAGS} -o hello-world hello-world.c
}

# Install step: put the binary into the staging directory
# ${D} is the destination root (staging directory for packaging)
# ${bindir} = /usr/bin on the target
do_install() {
    install -d ${D}${bindir}
    install -m 0755 hello-world ${D}${bindir}/hello-world
}
```

**Recipe naming convention:** The filename `hello-world_1.0.bb` follows the pattern `<name>_<version>.bb`. Bitbake derives the `PN` (package name) and `PV` (package version) from this filename.

#### Step 4: Write a Custom Image Recipe (Optional)

Instead of using `:append` in `local.conf` to add packages, you can define your own image recipe that extends a base image.

Create `meta-myproject/recipes-core/images/my-custom-image.bb`:

```bitbake
# Custom image definition

SUMMARY = "My custom embedded Linux image"
DESCRIPTION = "Based on core-image-base with project-specific packages"

# Inherit from the base image — pulls in all its packages and configuration
inherit core-image

# Start with everything from core-image-base
IMAGE_FEATURES += "ssh-server-openssh"

# Debug features (remove for production!)
EXTRA_IMAGE_FEATURES += "debug-tweaks"

# Your custom packages
IMAGE_INSTALL += "\
    hello-world \
    nano \
    htop \
    curl \
"
```

Now you can build with `bitbake my-custom-image` instead of appending packages to `local.conf`.

### Adding a Systemd Service

Most embedded systems need applications that start automatically at boot. Here's how to create a recipe that includes a systemd service.

Create the directory structure:
```
meta-myproject/recipes-apps/my-daemon/
├── my-daemon_1.0.bb
└── files/
    ├── my-daemon.sh
    └── my-daemon.service
```

**The service script** — `files/my-daemon.sh`:
```bash
#!/bin/sh
while true; do
    echo "$(date): my-daemon is running" >> /var/log/my-daemon.log
    sleep 60
done
```

**The systemd unit** — `files/my-daemon.service`:
```ini
[Unit]
Description=My Custom Daemon
After=network.target

[Service]
Type=simple
ExecStart=/usr/bin/my-daemon.sh
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
```

**The recipe** — `my-daemon_1.0.bb`:
```bitbake
SUMMARY = "My custom daemon service"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = " \
    file://my-daemon.sh \
    file://my-daemon.service \
"

S = "${WORKDIR}"

# Inherit the systemd class — handles service installation and enablement
inherit systemd

# Tell the systemd class which services to enable
SYSTEMD_SERVICE:${PN} = "my-daemon.service"

# Automatically start the service on boot
SYSTEMD_AUTO_ENABLE = "enable"

do_install() {
    # Install the script
    install -d ${D}${bindir}
    install -m 0755 ${WORKDIR}/my-daemon.sh ${D}${bindir}/my-daemon.sh

    # Install the systemd unit file
    install -d ${D}${systemd_system_unitdir}
    install -m 0644 ${WORKDIR}/my-daemon.service ${D}${systemd_system_unitdir}/my-daemon.service
}
```

### Modifying Existing Recipes with `.bbappend`

Sometimes you don't need a new recipe — you want to modify an *existing* one. That's what `.bbappend` files are for. They "append" to a recipe from another layer without touching the original.

**Example: Adding a custom config file to OpenSSH**

```
meta-myproject/recipes-connectivity/openssh/
├── openssh_%.bbappend           ← The % is a wildcard matching any version
└── files/
    └── sshd_config              ← Your custom SSH configuration
```

`openssh_%.bbappend`:
```bitbake
# Append to the openssh recipe from the core layer

# Add our custom config to the list of source files
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"
SRC_URI += "file://sshd_config"

# Override the installed config
do_install:append() {
    install -m 0644 ${WORKDIR}/sshd_config ${D}${sysconfdir}/ssh/sshd_config
}
```

**Key points:**
- `FILESEXTRAPATHS:prepend` tells Bitbake to look in *your* `files/` directory before the original recipe's
- The `%` wildcard in the filename matches any version, so your append works even when the base recipe is updated
- `:append` on a task adds your code *after* the original task runs

### Integrating the Layer with the ybsp Tool

Once your layer is ready, you need to register it so Bitbake knows about it.

#### Method 1: Manual (add to `bblayers.conf`)

Add the layer path to your `bblayers.conf`:
```bitbake
BBLAYERS ?= " \
    /yocto/poky/meta \
    /yocto/poky/meta-poky \
    /yocto/poky/meta-yocto-bsp \
    /yocto/layers/meta-myproject \
"
```

#### Method 2: Using `bitbake-layers` (recommended for verification)

```bash
source /yocto/poky/oe-init-build-env /yocto/build
bitbake-layers add-layer /yocto/layers/meta-myproject
```

This command validates the layer before adding it and will report errors if:
- `layer.conf` is missing or malformed
- Required layer dependencies are not met
- The layer is incompatible with the current Yocto release

You can verify the layer is recognized:
```bash
bitbake-layers show-layers
```

Expected output:
```
layer                 path                                      priority
==========================================================================
meta                  /yocto/poky/meta                          5
meta-poky             /yocto/poky/meta-poky                     5
meta-yocto-bsp        /yocto/poky/meta-yocto-bsp                5
myproject             /yocto/layers/meta-myproject              8
```

#### Method 3: With the ybsp Wizard

If your custom layer is hosted in a git repository, you can add it during **Step 3** of the wizard when prompted for extra layer URLs. If it's a local-only layer, place it in `/yocto/layers/` inside the container and add it manually to `bblayers.conf`.

### Building and Testing

After adding your layer:

```bash
# Verify Bitbake can parse your recipe
bitbake -s | grep hello-world

# Build just your recipe (fast iteration)
bitbake hello-world

# Build the full image with your recipe included
# (make sure hello-world is in IMAGE_INSTALL or your custom image)
bitbake my-custom-image
```

To inspect what your recipe produced:
```bash
# See the work directory for your recipe
ls /yocto/build/tmp/work/*/hello-world/1.0-r0/

# Check the installed files in the package staging area
ls /yocto/build/tmp/work/*/hello-world/1.0-r0/image/
```

### Best Practices

| Practice | Why |
|----------|-----|
| **One layer per project** | Keeps your customizations isolated and version-controllable |
| **Never modify Poky or BSP layers** | Use `.bbappend` to modify recipes from other layers |
| **Use `FILESEXTRAPATHS:prepend`** | Not `:append` — you want your files found *first* |
| **Pin `LAYERSERIES_COMPAT`** | Explicitly declare which Yocto releases your layer supports |
| **Use `inherit` wisely** | Classes like `systemd`, `cmake`, `autotools` save you from writing boilerplate |
| **Test recipes individually** | Run `bitbake <recipe>` before building the whole image |
| **Check with `bitbake-layers`** | Use `show-layers`, `show-recipes`, and `show-appends` to debug |

### Common Pitfalls

1. **Wrong `BBFILE_COLLECTIONS` name** — If the collection name in `layer.conf` doesn't match across all variables (`BBFILE_PATTERN_*`, `BBFILE_PRIORITY_*`, `LAYERCOMPAT_*`), the layer silently fails.

2. **Missing leading space in `:append`** — This is the #1 Yocto bug:
   ```bitbake
   # WRONG — values get concatenated without a space
   IMAGE_INSTALL:append = "hello-world"

   # CORRECT — note the leading space
   IMAGE_INSTALL:append = " hello-world"
   ```

3. **Recipe not in `IMAGE_INSTALL`** — Building a recipe (`bitbake hello-world`) does *not* add it to the image. You must explicitly include it in `IMAGE_INSTALL` or in a custom image recipe.

4. **`FILESEXTRAPATHS` using `:append` instead of `:prepend`** — If you append, original files are found first and your overrides are ignored.

5. **Forgetting `inherit systemd`** — If you install a `.service` file but don't inherit the `systemd` class, the service won't be enabled or managed.

6. **`SRC_URI` checksum mismatch** — If you modify a source file, the checksum cached by Bitbake becomes stale. Run `bitbake -c cleansstate <recipe>` to reset.
