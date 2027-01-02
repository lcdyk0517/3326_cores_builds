# ArkOS4Clone core builds

Cross-build recipes for libretro cores, standalone emulators, frontends and
runtime libraries for **RK3326** handhelds running ArkOS4Clone / dArkOS. The
reference host is Debian 13 x86_64, including Debian under WSL2.

## Repository layout

| Path | Purpose |
|------|---------|
| `build.sh` | Build entry point; runs one recipe or all of them |
| `scripts/build_<name>.sh` | One recipe per core / emulator |
| `scripts/common.sh` | Shared SDK discovery, toolchain and ccache helpers |
| `patch/` | Patches applied to upstream sources |
| `install.sh` | Copies build artifacts into an ArkOS4Clone checkout |
| `build-rm.sh` | Build a recipe, then remove its source checkout |

## Host setup

Install the host dependencies (the GCC 14 packages are for the glibc recipes):

```bash
sudo apt update
sudo apt install build-essential git cmake ninja-build pkg-config \
  autoconf automake libtool autotools-dev bison flex gawk texinfo \
  python3 perl curl wget ca-certificates patch unzip xz-utils bzip2 clang lld \
  bsdextrautils ccache gettext libvulkan-dev libsoxr-dev rustup \
  wayland-protocols qemu-user-static \
  gcc-14-aarch64-linux-gnu g++-14-aarch64-linux-gnu \
  gcc-14-arm-linux-gnueabihf g++-14-arm-linux-gnueabihf
```

Extract the complete RK3326 SDK into `rk3326-sdk-proper/` beside `build.sh`.
It must include the toolchains, sysroots, `host-tools/`, `jdk11/` and `ant/`,
and the directory must be writable. To use an SDK elsewhere, set `SDK_DIR`:

```bash
SDK_DIR=/path/to/sdk ./build.sh mgba
```

Set up Rust for the Rust-based cores:

```bash
rustup default stable
rustup target add aarch64-unknown-linux-gnu
```

## Building

```bash
./build.sh mgba                         # One recipe
./build.sh all                          # All recipes; stops on failure
./build.sh -k all                       # Skip failures, summarize at the end
./build.sh -f all                       # Rebuild even unchanged recipes
./build.sh --stamp <name>...            # Mark recipes as up to date
```

Recipe names match `scripts/build_<name>.sh` and are case-sensitive. Sources
are downloaded automatically. Outputs normally go into `output/`; DSperate
uses `dsperate-32/` and `dsperate-64/`, and OpenBOR uses `openbor-64/`.

Some recipes have extra requirements:

- **DSperate:** needs a sibling `../arkos4clone` checkout containing the 32-bit
  norotate SDL2 library, or set `ARKOS_DIR` / `SDL2_32` explicitly.
- **KrKr2:** its source repository is private, so `all` stops there; use `-k`
  to skip it, or set `KRKR2_REPO_URL` to an accessible mirror containing the
  pinned commit.
- **EmulationStation:** API credentials are not tracked by git. Create a `key`
  file in the repository root (already in `.gitignore`) with:

  ```bash
  SCREENSCRAPER_DEV_LOGIN="devid=<id>&devpassword=<password>"
  GAMESDB_APIKEY="<key>"
  ```

  The build script reads and validates these variables from that file.
- **hakuX-lr (original Xbox):** needs clang 19 or later. The core runs only on
  dArkOS (Debian 13) with the 5.10 kernel and RetroArch's `vulkan` video
  driver. `patch/hakux-lr-patch/hakux-lr.profdata.xz` is a profile recorded on an RK3326; the
  recipe explains how to record a new one after changing the code.
- **xbased (original Xbox):** needs clang 19 or later, lld, Debian's arm64
  cross libraries (the script lists missing ones) and Rust with the
  `aarch64-unknown-linux-gnu` target. It runs only on dArkOS (Debian 13) with
  the 5.10 kernel. `XBASED_PATCHES=0` builds the unmodified release, and
  `patch/xbased-patch/xbased.profdata.xz` is a profile recorded on an RK3326.
- **Vulkan WSI layer:** builds in a Debian 13 container and needs Docker instead
  of the SDK.

## Rebuild speed

`./build.sh all` skips recipes whose inputs (the recipe, shared scripts, the
patches it uses and the SDK environment files) are unchanged since their last
successful build. The check does not see edits inside the SDK sysroot or
rebuilds of recipes they depend on (for example `sdl2`), so use `-f` after
changing those.

Rebuilt recipes compile through `ccache` when it is installed. The cache lives
in `~/.cache/ccache` (20 GB by default; adjust with `CCACHE_MAXSIZE`) and
survives `rm -rf` of build directories. Set `USE_CCACHE=0` to disable it;
`./build.sh all` prints cache hits at the end. glibc and the Rust cores are not
cached.

## Vulkan

Vulkan is built into the same binaries as GLES, so the render API is chosen in
each emulator's settings. It requires the g29p1 Mali driver on the 5.10 kernel.
Covered: RetroArch (`vulkan` video driver; the hakuX-lr core needs it),
standalone Flycast and PPSSPP (through SDL2's KMSDRM `VK_KHR_display`),
SDL2/SDL3, DSperate and xbased (Vulkan only). Not covered: DuckStation (its
Vulkan renderer is disabled and it cannot make a KMS surface) and the GLES-only
cores.

`./build.sh vulkan-wsi-layer` builds Arm's Vulkan window-system integration
layer (pinned upstream vulkan-wsi-layer) for arm64 and armhf, replacing the
JeffyCN libmali-next build. It targets dArkOS (Debian 13) on the 5.10 kernel
only. It cross-builds with the SDK sysroots and GCC 14 (the SDK's GCC 8.3 is
too old for C++20), using the host's `wayland-protocols` and
`qemu-user-static` to run the SDK's wayland-scanner; no Docker is needed.

- `VK_KHR_display`: KMS apps present through the layer instead of libmali,
  giving working `vkWaitForPresentKHR` and MAILBOX ("vsync off").
- `VK_KHR_wayland_surface`: for apps inside a Wayland compositor, which must
  offer `zwp_linux_dmabuf_v1`. There is no X11 backend.

The patches in `patch/vulkan-wsi-layer-*` add MAILBOX, a fallback for planes
without `IN_FORMATS`, a cheaper present fence, what wlroots compositors
such as Sway need (no `zwp_linux_explicit_synchronization_v1`, implicit
modifiers), and libdrm 2.4.97 / SDK build compatibility. The layer allocates
from `/dev/dma_heap/system` (group `video`), which the 4.4 kernel lacks. Set
`DISABLE_WSI_LAYER=1` to bypass the layer for an app.

## Installing into ArkOS4Clone

```bash
./install.sh --dry-run                 # Preview replacements
./install.sh                           # Install into ../arkos4clone
./install.sh /path/to/arkos4clone      # Or set ARKOS_DIR
```

Copies all available built cores, emulators, assets and runtime libraries into
the ArkOS4Clone checkout's `rootfs/` layers. Missing builds are skipped.
User configuration, unbuilt cores and most launchers are preserved; compressed
cores are updated too.

Some launchers and default settings belong to one version of their program, so
installing that build replaces the ones in ArkOS4Clone. Change them here:

| Build | Installed along with it |
|-------|-------------------------|
| `ppsspp` | default settings from `scripts/ppsspp-defaults/` |
| `armsx2` | launcher and settings template from `scripts/armsx2-defaults/` |
| `azahar` | launchers from `scripts/azahar-defaults/` |
| `dolphinsa` | launcher and default settings from `scripts/dolphinsa-defaults/` |
| `kodi` | launcher from `scripts/kodi-defaults/` |
| `xbased` | launcher and default settings from `scripts/xbased-defaults/` |

Not installed, copy these by hand: `mame`, `ymir`, `dolphin-3326-osd`,
`dsperate-450-3326*`, `dsperate-460-3326*` and the `libretro_cores*` recipes.

The dArkOS layer is the shared base (ArkOS images apply the ArkOS layer on top
of it), so cores are always installed into the dArkOS layer and into the ArkOS
layer wherever it already carries them; everything else goes to the layer that
owns it. Existing files keep their permissions, and glibc stays under
`/opt/glibc-2.42/`. The standalone Flycast builds are installed under the names
the launchers use: `flycast-v2.0` as `flycast-2022` and `flycast-v2.7` as
`flycast` (`flycast-r7` is not built here). v2.7 keeps its settings in
`emu-v2.7.cfg`, the others share `emu.cfg`; its defaults are in
`patch/flycast-v2.7-defaults.patch`. Review the destination git diff before
committing.

## Notes

- The source for `flycast-r7` has been lost: its base commit and the commits
  cherry-picked on top of it are no longer known. We apologize for the
  inconvenience; this emulator will be removed in the next update.

## Acknowledgements

- [jokubasver](https://github.com/jokubasver) for contributions to this repository.
- [christianhaitian](https://github.com/christianhaitian) for most of the patches.

## License

The build scripts, recipes and patches in this repository are released under
the [MIT License](LICENSE).

Build outputs (emulator cores, binaries, libraries and other artifacts) are
not covered by the MIT License; they retain the licenses of their respective
upstream projects.
