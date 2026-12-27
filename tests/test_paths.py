"""Path startup regressions; requires Python 3 and Bash, no SDK/network."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[1]


def bash(code, *args, cwd, env=None):
    return subprocess.run(["bash", "-ec", code, "test", *map(str, args)],
                          cwd=cwd, env=env, text=True, capture_output=True)


class Paths(unittest.TestCase):
    def test_shell_syntax(self):
        for path in [*REPO.glob("*.sh"), *REPO.glob("scripts/*.sh")]:
            with self.subTest(script=path.name):
                result = subprocess.run(["bash", "-n", str(path)], capture_output=True)
                self.assertEqual(result.returncode, 0, result.stderr)

    def test_relocated_checkout_and_sdk(self):
        with tempfile.TemporaryDirectory(prefix="core paths ") as tmp:
            base = Path(tmp)
            checkout = base / "renamed checkout"
            shutil.copytree(REPO / "scripts", checkout / "scripts", symlinks=True)
            sdk = base / "external sdk"
            sdk.mkdir()
            (sdk / "environment-setup").touch()
            env = dict(os.environ, SDK_DIR="external sdk")
            result = bash('source "$1" ""; require_sdk; printf "%s\\n" "$ROOT_DIR" "$SDK_DIR"',
                          checkout / "scripts/common.sh", cwd=base, env=env)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.splitlines(), [str(checkout), str(sdk)])
            other = base / "other root"
            other.mkdir()
            result = bash('source "$1" "$2"; printf "%s\\n" "$ROOT_DIR"',
                          checkout / "scripts/common.sh", "other root", cwd=base, env=env)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), str(other))
            env.pop("SDK_DIR")
            result = bash('source "$1" ""; printf "%s\\n" "$SDK_DIR"',
                          checkout / "scripts/common.sh", cwd=base, env=env)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), str(checkout / "rk3326-sdk-proper"))

    def test_missing_sdk_stops_before_build(self):
        with tempfile.TemporaryDirectory(prefix="core startup ") as tmp:
            base = Path(tmp)
            checkout = base / "checkout"
            shutil.copytree(REPO / "scripts", checkout / "scripts", symlinks=True)
            env = dict(os.environ, SDK_DIR=str(base / "missing sdk"))
            scripts = list((checkout / "scripts").glob("build_*.sh"))
            for script in scripts:
                if not any(call in script.read_text() for call in ("require_sdk", "setup_rust_aarch64")):
                    continue
                with self.subTest(script=script.name):
                    result = subprocess.run(["bash", str(script)], cwd=base, env=env,
                                            capture_output=True, text=True, timeout=5)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("set SDK_DIR", result.stderr)
                    self.assertIn(str(base / "missing sdk/environment-setup"), result.stderr)
            self.assertEqual(sorted(p.name for p in checkout.iterdir()), ["scripts"])

    def test_launchers(self):
        with tempfile.TemporaryDirectory(prefix="core wrapper ") as tmp:
            base = Path(tmp)
            (base / "scripts").mkdir()
            for name in ("build.sh", "build-rm.sh"):
                shutil.copy(REPO / name, base / name)
            # Intentionally not executable: launchers must handle tracked 0644 recipes.
            (base / "scripts/build_probe.sh").write_text(
                '#!/bin/bash\nCORE_NAME="probe-source"\n'
                'mkdir -p "$1/probe-source"\nprintf "%s\\n" "$1"\n')
            for name in ("build.sh", "build-rm.sh"):
                result = subprocess.run(["bash", str(base / name), "probe"], cwd="/",
                                        capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.strip(), str(base))
            self.assertFalse((base / "probe-source").exists())


    def test_build_all(self):
        with tempfile.TemporaryDirectory(prefix="all cores ") as tmp:
            base = Path(tmp)
            (base / "scripts").mkdir()
            shutil.copy(REPO / "build.sh", base / "build.sh")
            for name in ("zeta", "alpha"):
                (base / f"scripts/build_{name}.sh").write_text(
                    f'printf "{name}\\n" >> "$1/order"\n')
            # Common helpers and the finalizer are not build recipes.
            (base / "scripts/common.sh").write_text("exit 99\n")
            (base / "scripts/finalize_glibc242_runtime.sh").write_text("exit 99\n")
            result = subprocess.run(["bash", str(base / "build.sh"), "all"],
                                    cwd="/", text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual((base / "order").read_text().splitlines(), ["alpha", "zeta"])
            (base / "order").unlink()
            (base / "scripts/build_alpha.sh").write_text("exit 7\n")
            result = subprocess.run(["bash", str(base / "build.sh"), "all"],
                                    cwd="/", text=True, capture_output=True)
            self.assertEqual(result.returncode, 7)
            self.assertIn("alpha failed", result.stderr)
            self.assertFalse((base / "order").exists())
            for script in (base / "scripts").glob("build_*.sh"):
                script.unlink()
            result = subprocess.run(["bash", str(base / "build.sh"), "all"],
                                    cwd="/", text=True, capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("no build scripts found", result.stderr)


    def test_sdk_environment_links_both_architectures(self):
        sdk = Path(os.environ.get("SDK_DIR", REPO / "rk3326-sdk-proper")).resolve()
        if not (sdk / "environment-setup").is_file():
            self.skipTest("SDK not installed")
        with tempfile.TemporaryDirectory(prefix="sdk smoke ") as tmp:
            base = Path(tmp)
            source = base / "main.c"
            source.write_text("int main(void) { return 0; }\n")
            for arch, gcc, machine in (("aarch64", "", "ARM aarch64"),
                                       ("arm", "", "ARM, EABI5"),
                                       ("aarch64", "gcc9", "ARM aarch64")):
                with self.subTest(arch=arch):
                    binary = base / arch
                    result = bash(
                        'source "$1" ""; setup_sdk_environment "$2" "$5"; '
                        '"$CC" $CFLAGS "$3" $LDFLAGS -o "$4"; '
                        '"$6" "$3" -o "$4.wrapped"',
                        REPO / "scripts/common.sh", arch, source, binary, gcc,
                        REPO / "scripts/sdk-cc.sh", gcc,
                        cwd=base, env=dict(os.environ, SDK_DIR=str(sdk)))
                    self.assertEqual(result.returncode, 0, result.stderr)
                    info = subprocess.check_output(["file", str(binary)], text=True)
                    self.assertIn(machine, info)
                    wrapped = subprocess.check_output(["file", str(binary) + ".wrapped"], text=True)
                    self.assertIn(machine, wrapped)


    def test_rust_linker_uses_sdk_shared_libraries(self):
        sdk = Path(os.environ.get("SDK_DIR", REPO / "rk3326-sdk-proper")).resolve()
        if not (sdk / "environment-setup").is_file():
            self.skipTest("SDK not installed")
        with tempfile.TemporaryDirectory(prefix="rust sdk libraries ") as tmp:
            base = Path(tmp)
            source = base / "main.c"
            source.write_text(
                '#include <pty.h>\n'
                'extern void dbus_get_version(int *, int *, int *);\n'
                'int main(void) { int a, b, c; dbus_get_version(&a, &b, &c); '
                'return openpty(&a, &b, 0, 0, 0); }\n')
            binary = base / "probe"
            result = subprocess.run(
                [str(REPO / "scripts/rust-linker-aarch64.sh"), str(source),
                 "-lutil", "-ldbus-1", "-o", str(binary)],
                env=dict(os.environ, SDK_DIR=str(sdk)), capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            dynamic = subprocess.check_output(["readelf", "-d", str(binary)], text=True)
            self.assertIn("libutil.so.1", dynamic)
            self.assertIn("libdbus-1.so.3", dynamic)


    def test_sdk_sdl2_package_with_gcc9(self):
        sdk = Path(os.environ.get("SDK_DIR", REPO / "rk3326-sdk-proper")).resolve()
        if not (sdk / "environment-setup").is_file():
            self.skipTest("SDK not installed")
        if not shutil.which("cmake"):
            self.skipTest("CMake not installed")
        with tempfile.TemporaryDirectory(prefix="sdk SDL2 ") as tmp:
            base = Path(tmp)
            (base / "CMakeLists.txt").write_text(
                'cmake_minimum_required(VERSION 3.16)\nproject(SDKSDL NONE)\n'
                'find_package(SDL2 2.0.18 REQUIRED CONFIG)\n'
                'get_target_property(lib SDL2::SDL2 IMPORTED_LOCATION)\n'
                'if(NOT EXISTS "${lib}")\nmessage(FATAL_ERROR "Missing SDL2 library")\nendif()\n')
            result = bash(
                'source "$1" ""; setup_sdk_environment aarch64 gcc9; '
                'cmake -S "$2" -B "$2/build" -DSDL2_DIR="$3"',
                REPO / "scripts/common.sh", base, REPO / "scripts/cmake/SDL2",
                cwd=base, env=dict(os.environ, SDK_DIR=str(sdk)))
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()