#!/usr/bin/env python3
"""Install build artifacts into ArkOS4Clone's source rootfs overlays."""
import argparse
from dataclasses import dataclass
import lzma
import os
from pathlib import Path, PurePosixPath
import shutil
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parent.parent
LAYERS = ("dArkOS", "ArkOS")


@dataclass
class Action:
    source: Path
    destination: Path
    member: str | None = None
    compressed: bool = False
    mode: int = 0o755


class Installer:
    def __init__(self, source, target):
        self.source = Path(source).resolve()
        self.target = Path(target).resolve()
        self.actions = {}
        for layer in LAYERS:
            path = self.target / "rootfs" / layer
            if not path.is_dir() or path.is_symlink():
                raise ValueError(f"Not an ArkOS4Clone checkout: missing real directory {path}")
        if (self.target / "rootfs").is_symlink():
            raise ValueError("rootfs must not be a symlink")

    def safe_destination(self, path):
        # Refuse symlinked directories. Resolve leaf library aliases only within
        # their image layer; absolute device symlinks must never refer to the host.
        layer = self.target / "rootfs" / path.relative_to(self.target / "rootfs").parts[0]
        seen = set()
        while True:
            if not path.is_relative_to(layer) or ".." in path.parts:
                raise ValueError(f"Destination escapes image layer: {path}")
            for parent in path.parents:
                if parent == layer:
                    break
                if parent.is_symlink():
                    raise ValueError(f"Symlinked destination directory: {parent}")
            if not path.is_symlink():
                if path.exists() and not path.is_file():
                    raise ValueError(f"Destination is not a file: {path}")
                return path
            if path in seen:
                raise ValueError(f"Symlink loop: {path}")
            seen.add(path)
            link = Path(os.readlink(path))
            path = layer / str(link).lstrip("/") if link.is_absolute() else path.parent / link
            path = Path(os.path.normpath(path))

    def add(self, source, relative, default="dArkOS", member=None, mode=None, layers=None):
        source = Path(source)
        if not source.is_file():
            return
        if not source.resolve().is_relative_to(self.source):
            raise ValueError(f"Source symlink escapes build checkout: {source}")
        relative = PurePosixPath(relative)
        if relative.is_absolute() or ".." in relative.parts:
            raise ValueError(f"Unsafe image path: {relative}")
        if layers is None:
            layers = [x for x in LAYERS if os.path.lexists(self.target / "rootfs" / x / relative)]
            layers = layers or [default]
        for layer in layers:
            destination = self.safe_destination(self.target / "rootfs" / layer / relative)
            # Keep an existing file's permissions so an install does not flip the
            # executable bit that git tracks; new files take the build's.
            if destination.is_file():
                file_mode = destination.stat().st_mode & 0o777
            elif mode is not None:
                file_mode = mode
            else:
                file_mode = 0o644 if str(relative).endswith(".so.xz") else source.stat().st_mode & 0o777
            action = Action(source.resolve(), destination, member, str(relative).endswith(".so.xz"), file_mode)
            previous = self.actions.get(destination)
            if previous and previous != action:
                raise ValueError(f"Conflicting artifacts for {destination}")
            self.actions[destination] = action

    def tree(self, source, relative, default="dArkOS", exclude=(), rename=None, skip_suffix=()):
        source = Path(source)
        rename = rename or {}
        layers = [x for x in LAYERS if (self.target / "rootfs" / x / relative).is_dir()]
        layers = layers or [default]
        if source.is_dir():
            for file in sorted(source.rglob("*")):
                if file.is_file():
                    if file.name.endswith(tuple(skip_suffix)):
                        continue
                    if ".git" in file.relative_to(source).parts:
                        continue
                    rel_path = file.relative_to(source).as_posix()
                    rel_path = rename.get(rel_path, rel_path)
                    rel = str(PurePosixPath(relative) / rel_path)
                    selected = [layer for layer in layers if file.name not in exclude
                                or not os.path.lexists(self.target / "rootfs" / layer / rel)]
                    self.add(file, rel, layers=selected)

    def plan(self):
        out = self.source / "output"
        for bits in ("32", "64"):
            cores = f"home/ark/.config/retroarch{'32' if bits == '32' else ''}/cores"
            for file in sorted((out / bits).glob("*_libretro.so")):
                in_darkos = False
                for layer in LAYERS:
                    for suffix in ("", ".xz"):
                        rel = f"{cores}/{file.name}{suffix}"
                        if os.path.lexists(self.target / "rootfs" / layer / rel):
                            self.add(file, rel, layers=[layer])
                            in_darkos = in_darkos or layer == "dArkOS"
                # The dArkOS layer is the shared base: dArkOS images use it alone and
                # ArkOS images get the ArkOS layer applied on top of it. A core that
                # only the ArkOS layer carries would leave dArkOS images with the base
                # image's older copy, so install it into dArkOS as well.
                if not in_darkos:
                    self.add(file, f"{cores}/{file.name}", layers=["dArkOS"])
            # The arq cores are built next to their sources, with their .info files.
            for file in sorted(self.source.glob(f"arq*-3326/out/{bits}/arq_*_libretro.*")):
                self.add(file, f"{cores}/{file.name}")
        files = {
            "output/opt/dolphinsa/defaults/dolphin.sh": "usr/local/bin/dolphin.sh",
            "output/batteryplus/batteryplus": "usr/local/bin/batteryplus",
            "output/usr/local/bin/kxstatus": "usr/local/bin/kxstatus",
            "output/home/ark/.config/retroarch/cores/azahar_libretro.so":
                "home/ark/.config/retroarch/cores/azahar_libretro.so",
            "output/home/ark/.config/retroarch/cores/azahar_libretro.info":
                "home/ark/.config/retroarch/cores/azahar_libretro.info",
            "output/home/ark/.config/retroarch/cores/hakux-lr_libretro.so":
                "home/ark/.config/retroarch/cores/hakux-lr_libretro.so",
            "output/home/ark/.config/retroarch/cores/hakux-lr_libretro.info":
                "home/ark/.config/retroarch/cores/hakux-lr_libretro.info",
            "output/opt/pymo/cpymo": "usr/local/bin/cpymo",
            "output/mednafen-stage/usr/bin/mednafen": "usr/local/bin/mednafen",
            "output/64/hypseus-singe": "opt/hypseus-singe/hypseus-singe",
            "dsperate-64/dsperate": "opt/DSperate/dsperate",
            "dsperate-32/dsperate": "opt/DSperate/dsperate32",
            "openbor-64/OpenBOR": "opt/OpenBorFF/OpenBOR",
            # Vulkan WSI layer: one manifest for both architectures.
            "output/vulkan-wsi-layer/64/libVkLayer_window_system_integration.so":
                "usr/lib/aarch64-linux-gnu/libVkLayer_window_system_integration.so",
            "output/vulkan-wsi-layer/32/libVkLayer_window_system_integration.so":
                "usr/lib/arm-linux-gnueabihf/libVkLayer_window_system_integration.so",
            "output/vulkan-wsi-layer/VkLayer_window_system_integration.json":
                "usr/share/vulkan/implicit_layer.d/VkLayer_window_system_integration.json",
        }
        for src, dest in files.items():
            default = "ArkOS" if "hypseus" in dest or "OpenBorFF" in dest else "dArkOS"
            self.add(self.source / src, dest, default)
        trees = {
            "duckstationsa": "duckstation", "fake08": "fake08",
            "dolphinsa": "dolphin", "flycastsa": "flycastsa", "freej2mesa": "freej2mesa",
            "freej2mesa-32": "freej2mesa-32", "mupen64plus": "mupen64plus",
            "retroarch": "retroarch", "retrorun": "retrorun",
            "rufflesa": "rufflesa", "scummvm": "scummvm",
            "yabasanshirosa": "yabasanshiro", "krkr2": "krkr2",
            "drastic-kk": "drastic-kk/libs",
            "armsx2": "armsx2", "malisx2": "malisx2", "kodi": "kodi",
            "xbased": "xbased",
        }
        # The standalone Flycast builds carry their version in the name, but the
        # launchers run flycast (v2.7) and flycast-2022 (v2.0). Each version is a
        # single binary with both renderers, so no separate -vulkan copy exists.
        flycast_names = {"flycast-v2.7": "flycast", "flycast-v2.0": "flycast-2022"}
        for src, dest in trees.items():
            self.tree(out / "opt" / src, f"opt/{dest}",
                      "ArkOS" if src in ("fake08", "mupen64plus", "scummvm") else "dArkOS",
                      exclude=("keymap.cfg",),
                      rename=flycast_names if src == "flycastsa" else None,
                      # The CJK font of ARMSX2 is a link to a system font. The OS has it already.
                      skip_suffix={"flycastsa": ("-vulkan",),
                                   "armsx2": ("NotoSansCJK-Regular.ttc",)}.get(src, ()))
        self.tree(self.source / "j2me-native/dist/phoneME-brick-jit-3326", "opt/phoneME",
                  exclude=("config.json",))
        self.tree(out / "usr/bin/emulationstation", "usr/bin/emulationstation")
        # DuckStation's program directory is pinned to /home/ark/.config/duckstation
        # by patch/duckstationsa.patch, so its package data belongs there.
        self.tree(out / "duckstation-data", "home/ark/.config/duckstation", "dArkOS")
        for src, dest in (("ppsspp-64", "ppsspp"), ("ppsspp-2021-64", "ppsspp-2021")):
            directory = out / "opt" / src
            self.add(directory / "PPSSPPSDL", f"opt/{dest}/PPSSPPSDL")
            packages = sorted(directory.glob("*.tar.gz"), key=lambda x: x.stat().st_mtime_ns)
            if packages and (directory / "PPSSPPSDL").is_file():
                # Recipes put assets in their package. Never extract arbitrary paths,
                # links or devices from an archive into the destination repository.
                with tarfile.open(packages[-1]) as archive:
                    names = set()
                    for item in archive:
                        name = PurePosixPath(item.name)
                        if name.is_absolute() or ".." in name.parts or not name.parts:
                            raise ValueError(f"Unsafe archive member: {item.name}")
                        if name.parts[0] != "assets" or ".git" in name.parts:
                            continue
                        if item.isdir():
                            continue
                        if not item.isfile() or item.name in names:
                            raise ValueError(f"Unsupported archive member: {item.name}")
                        names.add(item.name)
                        self.add(packages[-1], f"opt/{dest}/{name}", member=item.name, mode=item.mode & 0o777)
        # The settings PPSSPP was tested with go along with it. The console copies them next to the
        # games on its first boot, from the directory for its number of sticks. The launcher keeps the
        # current ones in ppsspp.ini.sdl.
        if (out / "opt/ppsspp-64/PPSSPPSDL").is_file():
            for sticks in ("dualJoy", "noneJoy"):
                for name in ("ppsspp.ini", "ppsspp.ini.sdl"):
                    self.add(self.source / "scripts/ppsspp-defaults/ppsspp.ini",
                             f"home/ark/.quirks/{sticks}/{name}", mode=0o755)
        # Launchers that belong to one version of their program go along with its build.
        for program, launcher in (
                ("opt/armsx2/bin/armsx2-sdl", "armsx2-defaults/armsx2.sh"),
                ("opt/kodi/bin/kodi", "kodi-defaults/kodi.sh"),
                ("opt/xbased/xbased", "xbased-defaults/xbased.sh"),
                ("home/ark/.config/retroarch/cores/azahar_libretro.so", "azahar-defaults/azahar.sh"),
                ("home/ark/.config/retroarch/cores/azahar_libretro.so", "azahar-defaults/azahar-dec.sh")):
            if (out / program).is_file():
                self.add(self.source / "scripts" / launcher,
                         f"usr/local/bin/{PurePosixPath(launcher).name}", mode=0o755)
        for version in ("sdl2", "sdl3"):
            for bits, arch in (("32", "arm-linux-gnueabihf"), ("64", "aarch64-linux-gnu")):
                for file in sorted((out / "opt" / version / bits).glob("*")):
                    if not file.is_file():
                        continue
                    base = file.name.startswith("libSDL2-2.0.so.") or file.name.startswith("libSDL3.so.")
                    if base:
                        named = ".rotate" in file.name or file.name.endswith(".auto")
                        name = file.name if named else file.name + ".norotate"
                        self.add(file, f"home/ark/.quirks/rotate/{version}/{bits}/{name}")
                    else:
                        self.add(file, f"usr/lib/{arch}/{file.name}")
        # glibc remains an isolated opt-in runtime; never replace system libc.
        for bits, stage in (("64", "glibc-2.42-stage"), ("32", "glibc-2.42-stage-32")):
            runtime = out / "glibc-2.42-runtime" / bits
            if runtime.is_dir():
                self.tree(runtime, f"opt/glibc-2.42/{bits}", "ArkOS")
                continue
            base = out / stage
            self.tree(base / "lib", f"opt/glibc-2.42/{bits}/lib", "ArkOS")
            for subdir in ("gconv", "audit"):
                self.tree(base / "usr/lib" / subdir,
                          f"opt/glibc-2.42/{bits}/usr/lib/{subdir}", "ArkOS")
        if not self.actions:
            raise ValueError("No built artifacts found. Run ./build.sh <name> first.")
        return list(self.actions.values())


def apply(actions):
    archives = {}
    try:
        for action in actions:
            action.destination.parent.mkdir(parents=True, exist_ok=True)
            fd, temporary = tempfile.mkstemp(prefix=".install-", dir=action.destination.parent)
            try:
                with os.fdopen(fd, "wb") as output:
                    if action.member:
                        if action.source not in archives:
                            archives[action.source] = tarfile.open(action.source)
                        source = archives[action.source].extractfile(action.member)
                    else:
                        source = action.source.open("rb")
                    with source:
                        if action.compressed:
                            with lzma.LZMAFile(output, "wb", preset=6) as compressed:
                                shutil.copyfileobj(source, compressed)
                        else:
                            shutil.copyfileobj(source, output)
                os.chmod(temporary, action.mode)
                os.replace(temporary, action.destination)
            finally:
                if os.path.exists(temporary):
                    os.unlink(temporary)
    finally:
        for archive in archives.values():
            archive.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", nargs="?", type=Path,
                        default=Path(os.environ.get("ARKOS_DIR", ROOT.parent / "arkos4clone")),
                        help="destination checkout (default: ARKOS_DIR or ../arkos4clone)")
    parser.add_argument("--dry-run", action="store_true", help="show replacements without writing files")
    args = parser.parse_args()
    try:
        installer = Installer(ROOT, args.target)
        actions = installer.plan()
        for action in actions:
            source = str(action.source.relative_to(ROOT))
            if action.member:
                source += ":" + action.member
            operation = "xz" if action.compressed else "copy"
            print(f"{operation}: {source} -> {action.destination.relative_to(installer.target)}")
        if not args.dry_run:
            apply(actions)
        print(f"{'Would install' if args.dry_run else 'Installed'} {len(actions)} files into {installer.target}")
        print("Missing build outputs are skipped; existing launchers and configuration are preserved,\n"
              "except these, which come from scripts/*-defaults along with their build: PPSSPP's default\n"
              "settings, ARMSX2's settings template, and the launchers of ARMSX2, Azahar, Dolphin, Kodi\n"
              "and xbased.")
    except (OSError, ValueError, tarfile.TarError, lzma.LZMAError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
