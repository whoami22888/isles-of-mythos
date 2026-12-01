#!/usr/bin/env python3
"""Unit tests for the Godot Android APK project-pack inspector and store rewrite."""
from __future__ import annotations

import os
import tempfile
import unittest
import zipfile
from pathlib import Path

import android_apk_pack as pack


def write_apk(path: Path, entries: dict[str, tuple[bytes, int]]) -> None:
    with zipfile.ZipFile(path, "w") as zf:
        for name, (data, compress) in entries.items():
            info = zipfile.ZipInfo(name)
            info.compress_type = compress
            zf.writestr(info, data)


class AndroidApkPackTests(unittest.TestCase):
    def test_deflate_project_binary_fails_check(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            apk = Path(td) / "bad.apk"
            write_apk(
                apk,
                {
                    "assets/project.binary": (b"ECFG" + b"\x00" * 8, zipfile.ZIP_DEFLATED),
                    "assets/assets.sparsepck": (b"GDPC" + b"\x00" * 8, zipfile.ZIP_STORED),
                },
            )
            result = pack.inspect_apk(apk)
            self.assertFalse(result["ok"])
            self.assertTrue(any("DEFLATE" in error for error in result["errors"]))
            self.assertEqual(pack.cmd_check(apk), 1)

    def test_stored_project_binary_and_sparsepck_pass(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            apk = Path(td) / "good.apk"
            write_apk(
                apk,
                {
                    "assets/project.binary": (b"ECFG" + b"\x00" * 8, zipfile.ZIP_STORED),
                    "assets/assets.sparsepck": (b"GDPC" + b"\x00" * 8, zipfile.ZIP_STORED),
                    "assets/_cl_": (b"\x00" * 4, zipfile.ZIP_STORED),
                },
            )
            result = pack.inspect_apk(apk)
            self.assertEqual(result["errors"], [])
            self.assertTrue(result["ok"])
            self.assertEqual(pack.cmd_check(apk), 0)

    def test_missing_pack_fails_check(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            apk = Path(td) / "empty.apk"
            write_apk(apk, {"assets/readme.txt": (b"no pack", zipfile.ZIP_STORED)})
            result = pack.inspect_apk(apk)
            self.assertFalse(result["ok"])
            self.assertTrue(any("missing" in error for error in result["errors"]))

    def test_store_rewrites_deflate_project_binary(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            src = Path(td) / "in.apk"
            out = Path(td) / "out.apk"
            write_apk(
                src,
                {
                    "META-INF/CERT.SF": (b"sig", zipfile.ZIP_STORED),
                    "assets/project.binary": (b"ECFG" + b"payload", zipfile.ZIP_DEFLATED),
                    "assets/assets.sparsepck": (b"GDPC" + b"index", zipfile.ZIP_STORED),
                    "lib/arm64-v8a/libgodot_android.so": (b"so", zipfile.ZIP_STORED),
                },
            )
            self.assertEqual(pack.main(["store", str(src), "--output", str(out)]), 0)
            with zipfile.ZipFile(out) as zf:
                names = zf.namelist()
                self.assertNotIn("META-INF/CERT.SF", names)
                info = zf.getinfo("assets/project.binary")
                self.assertEqual(info.compress_type, zipfile.ZIP_STORED)
                self.assertEqual(zf.read("assets/project.binary"), b"ECFG" + b"payload")
            self.assertEqual(pack.cmd_check(out), 0)


    def test_empty_project_binary_is_reported_once(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            apk = Path(td) / "empty-binary.apk"
            write_apk(apk, {
                "assets/project.binary": (b"", zipfile.ZIP_STORED),
                "assets/assets.sparsepck": (b"GDPC" + b"\x00" * 8, zipfile.ZIP_STORED),
            })
            errors = pack.inspect_apk(apk)["errors"]
            self.assertEqual([e for e in errors if "project.binary is empty" in e], ["assets/project.binary is empty"])

    def test_missing_build_tool_raises_handleable_error(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            saved = {key: os.environ.pop(key, None) for key in ("ANDROID_HOME", "ANDROID_SDK_ROOT", "PATH")}
            os.environ["PATH"] = td
            try:
                with self.assertRaises(pack.BuildToolNotFound):
                    pack.find_build_tool("zipalign", td)
                self.assertFalse(issubclass(pack.BuildToolNotFound, SystemExit))
                apk = Path(td) / "in.apk"
                write_apk(apk, {
                    "assets/project.binary": (b"ECFG" + b"\x00" * 8, zipfile.ZIP_DEFLATED),
                    "assets/assets.sparsepck": (b"GDPC" + b"\x00" * 8, zipfile.ZIP_STORED),
                })
                keystore = Path(td) / "release.keystore"
                keystore.write_bytes(b"not-used")
                args = ["store", str(apk), "--keystore", str(keystore), "--storepass", "x", "--build-tools", td]
                self.assertEqual(pack.main(args), 1)
            finally:
                for key, value in saved.items():
                    if value is None:
                        os.environ.pop(key, None)
                    else:
                        os.environ[key] = value

    def test_store_preserves_utf8_names_while_clearing_data_descriptor_bit(self) -> None:
        # Review on PR #306 claimed `flag_bits & ~0x8` clears the UTF-8 flag. In APPNOTE 4.4.4,
        # bit 3 (0x8) is the data-descriptor flag; the UTF-8 (EFS) flag is bit 11 (0x800).
        with tempfile.TemporaryDirectory() as td:
            src = Path(td) / "src.apk"
            write_apk(src, {
                "assets/project.binary": (b"ECFG" + b"\x00" * 8, zipfile.ZIP_DEFLATED),
                "assets/assets.sparsepck": (b"GDPC" + b"\x00" * 8, zipfile.ZIP_STORED),
                "assets/l\u00e9gende.txt": (b"x", zipfile.ZIP_DEFLATED),
            })
            out = Path(td) / "out.apk"
            pack.rewrite_stored(src, out)
            with zipfile.ZipFile(out) as zf:
                info = zf.getinfo("assets/l\u00e9gende.txt")
                self.assertTrue(info.flag_bits & 0x800)
                self.assertFalse(info.flag_bits & 0x8)
                self.assertEqual(zf.read(info), b"x")


if __name__ == "__main__":
    unittest.main()
