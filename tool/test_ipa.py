"""Offline contract tests. No IPA, device executable or signing material is fabricated."""
import plistlib
import re
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile
from ios_ipa import NAME, ROOT, check_archive, device, read_info


class PackageRules(unittest.TestCase):
    def test_versioned_release_is_published_by_codemagic(self):
        pubspec = (ROOT / "pubspec.yaml").read_text(encoding="utf8")
        version = re.search(r"^version:\s+([\d.]+)\+\d+", pubspec, re.M).group(1)
        self.assertEqual(NAME, f"Tamareeni-{version}-iOS-Unsigned.ipa")
        pipeline = (ROOT / "codemagic.yaml").read_text(encoding="utf8")
        self.assertIn("  ios-unsigned-sideloadly:", pipeline)
        self.assertIn("flutter build ios --release --no-codesign", pipeline)
        self.assertNotIn("--simulator", pipeline)
        self.assertIn("build/ios/iphoneos/Runner.app", pipeline)
        self.assertIn(f"shasum -a 256 -c {NAME}.sha256", pipeline)
        items = [line.strip() for line in pipeline.split("artifacts:")[-1].splitlines()]
        for suffix in ("", ".sha256"):
            self.assertIn(f"- build/ios/ipa/{NAME}{suffix}", items)
        for doc in ("CODEMAGIC_SETUP_AR.md", "SIDELOADLY_INSTALL_AR.md"):
            self.assertIn(NAME, (ROOT / doc).read_text(encoding="utf8"))

    def test_arm64_simulator_is_not_device(self):
        with patch("ios_ipa.subprocess.run"), patch("ios_ipa.subprocess.check_output",
                return_value="    platform IOSSIMULATOR\n"):
            with self.assertRaises(ValueError):
                device(Path("simulator"))

    def test_ios_build_command_is_accepted(self):
        with patch("ios_ipa.subprocess.run"), patch("ios_ipa.subprocess.check_output",
                return_value="      cmd LC_BUILD_VERSION\n platform IOS\n minos 15.0\n"):
            device(Path("device"))

    def test_bundle_and_platform(self):
        info = dict(CFBundleDisplayName="تماريني", CFBundleIdentifier="com.yaser.tamareeni",
                    CFBundleSupportedPlatforms=["iPhoneOS"], CFBundlePackageType="APPL",
                    CFBundleExecutable="Runner")
        self.assertEqual(read_info(plistlib.dumps(info)), info)
        for key, value in [("CFBundleExecutable", "../Runner"), ("CFBundleIdentifier", "wrong.id"),
                           ("CFBundleSupportedPlatforms", ["iPhoneSimulator"])]:
            with self.assertRaises(ValueError):
                read_info(plistlib.dumps({**info, key: value}))

    def test_reject_extra_root_and_escape(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "invalid.zip"
            for bad in ["folder/Payload/Runner.app/Info.plist", "Payload/Runner.app/../other", "__MACOSX/file"]:
                with ZipFile(path, "w") as archive:
                    archive.writestr(bad, b"")
                with self.assertRaises(ValueError):
                    check_archive(path, Path(tmp))
