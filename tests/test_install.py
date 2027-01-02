"""Installer integration checks using tiny artifacts and temporary checkouts."""
import importlib.util
import io
import lzma
from pathlib import Path
import sys
import tarfile
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location(
    "install_builds", Path(__file__).resolve().parents[1] / "scripts/install_builds.py")
installer = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = installer
SPEC.loader.exec_module(installer)


class InstallTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root / "builds"
        self.source.mkdir()
        self.target = self.root / "arkos4clone"
        for layer in installer.LAYERS:
            (self.target / "rootfs" / layer).mkdir(parents=True)

    def file(self, path, data=b"new", mode=0o755):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        path.chmod(mode)
        return path

    def image(self, relative, layer="dArkOS"):
        return self.target / "rootfs" / layer / relative

    def plan(self):
        return installer.Installer(self.source, self.target).plan()

    def test_core_overlays_and_compressed_copies(self):
        self.file(self.source / "output/64/snes9x_libretro.so")
        rel = "home/ark/.config/retroarch/cores/snes9x_libretro.so"
        self.file(self.image(rel), b"old")
        self.file(self.image(rel + ".xz"), lzma.compress(b"old"), mode=0o644)
        self.file(self.image(rel, "ArkOS"), b"overlay")
        self.file(self.image(rel.replace("snes9x", "unbuilt")), b"keep")
        actions = self.plan()
        self.assertEqual(len(actions), 3)
        # Planning/dry-run must not mutate either layer.
        self.assertEqual(self.image(rel).read_bytes(), b"old")
        installer.apply(actions)
        self.assertEqual(self.image(rel).read_bytes(), b"new")
        self.assertEqual(self.image(rel, "ArkOS").read_bytes(), b"new")
        self.assertEqual(lzma.decompress(self.image(rel + ".xz").read_bytes()), b"new")
        self.assertEqual(self.image(rel.replace("snes9x", "unbuilt")).read_bytes(), b"keep")
        self.assertEqual(self.image(rel + ".xz").stat().st_mode & 0o777, 0o644)

    def test_existing_permissions_are_kept_and_new_files_take_the_builds(self):
        # git tracks the executable bit, so an install must not flip it.
        self.file(self.source / "output/64/a_libretro.so", mode=0o755)
        self.file(self.source / "output/64/b_libretro.so", mode=0o644)
        self.file(self.source / "output/64/c_libretro.so", mode=0o755)
        cores = "home/ark/.config/retroarch/cores/"
        self.file(self.image(cores + "a_libretro.so"), b"old", mode=0o644)
        self.file(self.image(cores + "b_libretro.so"), b"old", mode=0o755)
        installer.apply(self.plan())
        self.assertEqual(self.image(cores + "a_libretro.so").stat().st_mode & 0o777, 0o644)
        self.assertEqual(self.image(cores + "b_libretro.so").stat().st_mode & 0o777, 0o755)
        self.assertEqual(self.image(cores + "c_libretro.so").stat().st_mode & 0o777, 0o755)

    def test_core_only_in_the_arkos_layer_also_reaches_darkos(self):
        self.file(self.source / "output/32/snes9x_libretro.so")
        rel = "home/ark/.config/retroarch32/cores/snes9x_libretro.so"
        self.file(self.image(rel, "ArkOS"), b"old")
        installer.apply(self.plan())
        self.assertEqual(self.image(rel, "ArkOS").read_bytes(), b"new")
        self.assertEqual(self.image(rel).read_bytes(), b"new")

    def test_duckstation_data_goes_to_its_pinned_program_directory(self):
        self.file(self.source / "output/duckstation-data/resources/roboto-regular.ttf", mode=0o644)
        self.file(self.source / "output/duckstation-data/database/gamedb.yaml", mode=0o644)
        keep = self.file(self.image("home/ark/.config/duckstation/settings.ini"), b"mine", mode=0o644)
        installer.apply(self.plan())
        base = "home/ark/.config/duckstation/"
        self.assertEqual(self.image(base + "resources/roboto-regular.ttf").read_bytes(), b"new")
        self.assertEqual(self.image(base + "database/gamedb.yaml").read_bytes(), b"new")
        self.assertEqual(keep.read_bytes(), b"mine")

    def test_git_entries_are_not_copied(self):
        self.file(self.source / "output/opt/scummvm/themes/.git", b"gitdir: elsewhere")
        self.file(self.source / "output/opt/scummvm/themes/theme.ini")
        installer.apply(self.plan())
        self.assertTrue(self.image("opt/scummvm/themes/theme.ini", "ArkOS").is_file())
        self.assertFalse(self.image("opt/scummvm/themes/.git", "ArkOS").exists())
        self.assertFalse(self.image("opt/scummvm/themes/.git").exists())

    def test_partial_build_maps_architecture_and_preserves_launcher(self):
        self.file(self.source / "output/32/gpsp_libretro.so")
        self.file(self.source / "output/opt/retroarch/bin/retroarch")
        launcher = self.file(self.image("usr/local/bin/retroarch", "ArkOS"), b"#!/bin/sh\nlauncher")
        installer.apply(self.plan())
        self.assertEqual(self.image("home/ark/.config/retroarch32/cores/gpsp_libretro.so").read_bytes(), b"new")
        self.assertEqual(self.image("opt/retroarch/bin/retroarch").stat().st_mode & 0o777, 0o755)
        self.assertEqual(launcher.read_bytes(), b"#!/bin/sh\nlauncher")

    def test_sdl_rotation_and_versioned_library_alias(self):
        self.file(self.source / "output/opt/sdl3/64/libSDL3.so.0.4.16")
        self.file(self.source / "output/opt/sdl3/64/libSDL3_image.so.0")
        real = self.file(self.image("usr/lib/aarch64-linux-gnu/libSDL3_image.so.0.4.6"), b"old")
        alias = real.with_name("libSDL3_image.so.0")
        alias.symlink_to(real.name)
        installer.apply(self.plan())
        self.assertTrue(alias.is_symlink())
        self.assertEqual(real.read_bytes(), b"new")
        self.assertEqual(self.image("home/ark/.quirks/rotate/sdl3/64/libSDL3.so.0.4.16.norotate").read_bytes(), b"new")

    def test_sdl_auto_rotation_library_keeps_its_name(self):
        # clone.sh looks for <version>.auto, not <version>.auto.norotate.
        for name in ("libSDL3.so.0.4.20", "libSDL3.so.0.4.20.auto", "libSDL3.so.0.4.20.rotate90"):
            self.file(self.source / "output/opt/sdl3/64" / name)
        installer.apply(self.plan())
        installed = sorted(p.name for p in self.image("home/ark/.quirks/rotate/sdl3/64").iterdir())
        self.assertEqual(installed, ["libSDL3.so.0.4.20.auto", "libSDL3.so.0.4.20.norotate",
                                     "libSDL3.so.0.4.20.rotate90"])

    def test_armsx2_is_installed_whole(self):
        out = self.source / "output/opt/armsx2"
        launcher = self.file(self.source / "scripts/armsx2-defaults/armsx2.sh")
        old = self.file(self.image("usr/local/bin/armsx2.sh"), b"old", mode=0o644)
        lib = self.file(self.image("opt/armsx2/lib/libz.so.1"), b"keep")
        self.file(out / "bin/resources/shaders/vulkan/tfx.glsl", mode=0o644)
        self.file(out / "PCSX2.ini.template")
        # Without a new program its launcher stays as it is.
        installer.apply(self.plan())
        self.assertEqual(old.read_bytes(), b"old")
        self.file(out / "bin/armsx2-sdl")
        self.file(out / "bin/armsx2-sdl.glibc242")
        # A link to a system font, which may or may not exist on the build PC.
        font = self.file(self.root / "NotoSansCJK-Regular.ttc")
        (out / "bin/resources/fonts").mkdir()
        (out / "bin/resources/fonts/NotoSansCJK-Regular.ttc").symlink_to(font)
        installer.apply(self.plan())
        for name in ("bin/armsx2-sdl", "bin/armsx2-sdl.glibc242", "PCSX2.ini.template",
                     "bin/resources/shaders/vulkan/tfx.glsl"):
            self.assertEqual(self.image("opt/armsx2/" + name).read_bytes(), b"new")
        self.assertEqual(old.read_bytes(), launcher.read_bytes())
        self.assertEqual(old.stat().st_mode & 0o777, 0o644)
        self.assertEqual(lib.read_bytes(), b"keep")

    def test_programs_with_their_own_output_directories(self):
        cores = "home/ark/.config/retroarch/cores/"
        for build, image in {
                "output/opt/malisx2/libvulkan_malisx2.so": "opt/malisx2/libvulkan_malisx2.so",
                "output/opt/malisx2/malisx2.json": "opt/malisx2/malisx2.json",
                "output/opt/kodi/bin/kodi": "opt/kodi/bin/kodi",
                "scripts/kodi-defaults/kodi.sh": "usr/local/bin/kodi.sh",
                "output/opt/xbased/xbased": "opt/xbased/xbased",
                "output/opt/xbased/fonts/Play-Regular.ttf": "opt/xbased/fonts/Play-Regular.ttf",
                "scripts/xbased-defaults/xbased.sh": "usr/local/bin/xbased.sh",
                "output/usr/local/bin/kxstatus": "usr/local/bin/kxstatus",
                f"output/{cores}azahar_libretro.so": cores + "azahar_libretro.so",
                f"output/{cores}azahar_libretro.info": cores + "azahar_libretro.info",
                f"output/{cores}hakux-lr_libretro.so": cores + "hakux-lr_libretro.so",
                f"output/{cores}hakux-lr_libretro.info": cores + "hakux-lr_libretro.info",
                "scripts/azahar-defaults/azahar.sh": "usr/local/bin/azahar.sh",
                "scripts/azahar-defaults/azahar-dec.sh": "usr/local/bin/azahar-dec.sh",
                "arqPSX-3326/out/64/arq_psx_libretro.so": cores + "arq_psx_libretro.so",
                "arqPSX-3326/out/64/arq_psx_libretro.info": cores + "arq_psx_libretro.info",
                "arqgba-3326/out/32/arq_gba_libretro.so":
                    "home/ark/.config/retroarch32/cores/arq_gba_libretro.so",
                "j2me-native/dist/phoneME-brick-jit-3326/bin/cldc_vm": "opt/phoneME/bin/cldc_vm"}.items():
            with self.subTest(build=build):
                self.file(self.source / build, build.encode())
        self.file(self.source / "j2me-native/dist/phoneME-brick-jit-3326/config.json")
        config = self.file(self.image("opt/phoneME/config.json"), b"mine")
        actions = self.plan()
        self.assertEqual(len(actions), 18)
        installer.apply(actions)
        for action in actions:
            self.assertEqual(action.destination.read_bytes(),
                             str(action.source.relative_to(self.source.resolve())).encode())
        self.assertEqual(self.image("usr/local/bin/kodi.sh").stat().st_mode & 0o777, 0o755)
        self.assertEqual(config.read_bytes(), b"mine")

    def test_source_aliases_resolve_once(self):
        real = self.file(self.source / "output/opt/mupen64plus/libmupen64plus.so.2.0.0")
        (real.parent / "libmupen64plus.so.2").symlink_to(real.name)
        real_dest = self.file(self.image("opt/mupen64plus/libmupen64plus.so.2.0.0", "ArkOS"))
        (real_dest.parent / "libmupen64plus.so.2").symlink_to(real_dest.name)
        actions = self.plan()
        self.assertEqual(len(actions), 1)
        installer.apply(actions)

    def test_flycast_builds_install_under_launcher_names(self):
        for name in ("flycast-v2.0", "flycast-v2.7", "flycast-v2.0-vulkan", "flycast-v2.7-vulkan"):
            self.file(self.source / "output/opt/flycastsa" / name)
        self.image("opt/flycastsa/flycast-2022").parent.mkdir(parents=True, exist_ok=True)
        installer.apply(self.plan())
        installed = sorted(p.name for p in self.image("opt/flycastsa/x").parent.iterdir())
        self.assertEqual(installed, ["flycast", "flycast-2022"])

    def test_isolated_glibc_and_configuration_preserved(self):
        self.file(self.source / "output/glibc-2.42-stage/lib/libc.so.6")
        self.file(self.source / "output/glibc-2.42-stage/usr/lib/crt1.o")
        self.file(self.source / "output/opt/freej2mesa/keymap.cfg", b"new config")
        self.file(self.source / "output/opt/freej2mesa/sdl_interface")
        self.file(self.source / "output/opt/freej2mesa-32/keymap.cfg", b"initial config")
        config = self.file(self.image("opt/freej2mesa/keymap.cfg"), b"custom")
        stdcpp = self.file(self.image("opt/glibc-2.42/64/lib/libstdc++.so.6", "ArkOS"), b"keep")
        installer.apply(self.plan())
        self.assertEqual(self.image("opt/glibc-2.42/64/lib/libc.so.6", "ArkOS").read_bytes(), b"new")
        self.assertFalse(self.image("lib/libc.so.6").exists())
        self.assertEqual(config.read_bytes(), b"custom")
        self.assertEqual(self.image("opt/freej2mesa-32/keymap.cfg").read_bytes(), b"initial config")
        self.assertEqual(stdcpp.read_bytes(), b"keep")

    def package(self, member="assets/font.ttf", kind=tarfile.REGTYPE):
        self.file(self.source / "output/opt/ppsspp-64/PPSSPPSDL")
        archive = self.source / "output/opt/ppsspp-64/test.tar.gz"
        with tarfile.open(archive, "w:gz") as output:
            item = tarfile.TarInfo(member)
            item.type = kind
            item.mode = 0o644
            if kind == tarfile.REGTYPE:
                item.size = 5
                output.addfile(item, io.BytesIO(b"asset"))
            else:
                item.linkname = "/etc/passwd"
                output.addfile(item)

    def test_ppsspp_packaged_assets(self):
        self.package()
        installer.apply(self.plan())
        self.assertEqual(self.image("opt/ppsspp/assets/font.ttf").read_bytes(), b"asset")
        self.assertFalse(self.image("opt/ppsspp/test.tar.gz").exists())

    def test_ppsspp_default_settings_come_with_its_build(self):
        self.file(self.source / "scripts/ppsspp-defaults/ppsspp.ini", b"tested", mode=0o644)
        self.file(self.source / "output/64/snes9x_libretro.so")
        base = "home/ark/.quirks/"
        controls = self.file(self.image(base + "dualJoy/controls.ini"), b"mine")
        old = self.file(self.image(base + "dualJoy/ppsspp.ini.sdl"), b"old")
        # Without a new PPSSPP, its settings stay as they are.
        installer.apply(self.plan())
        self.assertEqual(old.read_bytes(), b"old")
        self.file(self.source / "output/opt/ppsspp-64/PPSSPPSDL")
        installer.apply(self.plan())
        for sticks in ("dualJoy", "noneJoy"):
            for name in ("ppsspp.ini", "ppsspp.ini.sdl"):
                self.assertEqual(self.image(f"{base}{sticks}/{name}").read_bytes(), b"tested")
        self.assertEqual(controls.read_bytes(), b"mine")

    def test_unsafe_archive_rejected_before_any_copy(self):
        for name, kind in (("assets/../../escape", tarfile.REGTYPE), ("assets/link", tarfile.SYMTYPE)):
            with self.subTest(name=name):
                self.package(name, kind)
                with self.assertRaises(ValueError):
                    self.plan()
                self.assertFalse(self.image("opt/ppsspp/PPSSPPSDL").exists())

    def test_symlink_directory_escape_rejected(self):
        self.file(self.source / "output/batteryplus/batteryplus")
        (self.image("usr")).symlink_to(self.root, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "Symlinked destination"):
            self.plan()

    def test_symlink_file_escape_rejected(self):
        self.file(self.source / "output/batteryplus/batteryplus")
        leaf = self.image("usr/local/bin/batteryplus")
        leaf.parent.mkdir(parents=True)
        leaf.symlink_to("../../../../../outside")
        with self.assertRaisesRegex(ValueError, "escapes image layer"):
            self.plan()

    def test_absolute_device_alias_stays_in_image(self):
        self.file(self.source / "output/batteryplus/batteryplus")
        leaf = self.image("usr/local/bin/batteryplus")
        leaf.parent.mkdir(parents=True)
        leaf.symlink_to("/opt/batteryplus")
        installer.apply(self.plan())
        self.assertEqual(self.image("opt/batteryplus").read_bytes(), b"new")
        self.assertTrue(leaf.is_symlink())

    def test_empty_build_and_invalid_checkout(self):
        with self.assertRaisesRegex(ValueError, "No built artifacts"):
            self.plan()
        with self.assertRaisesRegex(ValueError, "Not an ArkOS4Clone"):
            installer.Installer(self.source, self.root)


if __name__ == "__main__":
    unittest.main()
