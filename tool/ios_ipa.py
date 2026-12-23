"""Package the real iphoneos product only. Publish only after verification."""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import stat
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "build/ios"
APP = BASE / "iphoneos/Runner.app"
NAME = "Tamareeni-2.8.0-iOS-Unsigned.ipa"
PREFIX = "Payload/Runner.app/"
STAGED = BASE / "unsigned-staging" / NAME
OUTPUT = BASE / "ipa"


def check(ok, message):
    if not ok:
        raise ValueError(message)


def read_info(raw):
    info = plistlib.loads(raw)
    check(info["CFBundleIdentifier"] == "com.yaser.tamareeni", "Unexpected identifier")
    check(info["CFBundleDisplayName"] == "تماريني", "App display name")
    check(info.get("CFBundleSupportedPlatforms") == ["iPhoneOS"], "Physical device only")
    check(info["CFBundlePackageType"] == "APPL", "Application bundle required")
    exe = info["CFBundleExecutable"]
    check(re.fullmatch(r"[A-Za-z0-9_-]+", exe), "Unsafe executable name")
    return info


def device(binary):
    subprocess.run(["xcrun", "lipo", str(binary), "-verify_arch", "arm64"], check=True)
    platforms = subprocess.check_output(
        ["xcrun", "vtool", "-arch", "arm64", "-show-build", str(binary)], text=True)
    check(re.search(r"^\s*platform\s+IOS\s*$", platforms, re.M), f"Not device iOS: {binary.name}")
    check("SIMULATOR" not in platforms, "Simulator slice detected")


def validate_product():
    check(APP.is_dir() and not APP.is_symlink(), "Missing actual iphoneos/Runner.app")
    info = read_info((APP / "Info.plist").read_bytes())
    version = re.search(r"^version: ([\d.]+)\+(\d+)", (ROOT / "pubspec.yaml").read_text(encoding="utf8"), re.M)
    check((info["CFBundleShortVersionString"], info["CFBundleVersion"]) == version.groups(), "Release version")
    check(not (APP / "embedded.mobileprovision").exists(), "Provisioning profile already embedded")
    check(not (APP / "_CodeSignature").exists(), "Main application already signed")
    binary = APP / info["CFBundleExecutable"]
    check(os.access(binary, os.X_OK), "Missing executable permission")
    device(binary)
    for name in ("App", "Flutter"):
        device(APP / "Frameworks" / (name + ".framework") / name)
    for framework in (APP / "Frameworks").glob("*.framework"):
        if framework.stem not in ("App", "Flutter"):
            f = plistlib.loads((framework / "Info.plist").read_bytes())
            device(framework / f["CFBundleExecutable"])
    return info


def check_archive(path, app):
    with zipfile.ZipFile(path) as archive:
        check(archive.testzip() is None, "Corrupt ZIP member")
        names = archive.namelist()
        check(len(names) == len(set(names)), "Duplicate ZIP names")
        for entry in names:
            check((entry == "Payload/" or entry.startswith(PREFIX)) and
                  ".." not in PurePosixPath(entry).parts and "\\" not in entry, f"Unexpected path: {entry}")
        info = read_info(archive.read(PREFIX + "Info.plist"))
        assets = "Frameworks/App.framework/flutter_assets/"
        for file in (info["CFBundleExecutable"], "Frameworks/App.framework/App",
                     "Frameworks/Flutter.framework/Flutter", "Assets.car",
                     assets + "AssetManifest.bin", assets + "assets/fonts/Cairo.ttf",
                     assets + "assets/data/nutrition_seed.json",
                     assets + "assets/posters/machine_sources.json"):
            check(archive.getinfo(PREFIX + file).file_size > 0, "Missing " + file)
        for folder in ("editorial", "posters", "data"):
            for source in (ROOT / "assets" / folder).iterdir():
                if source.is_file() and not source.name.startswith("."):
                    name = PREFIX + assets + "assets/" + folder + "/" + source.name
                    check(archive.read(name) == source.read_bytes(), "Asset mismatch " + name)
        # Ensure ditto preserved every file, POSIX executable bits and symlink targets.
        for file in app.rglob("*"):
            if file.is_dir() and not file.is_symlink():
                continue
            name = PREFIX + file.relative_to(app).as_posix()
            member = archive.getinfo(name)
            mode = member.external_attr >> 16
            if file.is_symlink():
                check(stat.S_ISLNK(mode) and os.fsdecode(archive.read(name)) == os.readlink(file),
                      "Symlink changed " + name)
                check(app.resolve() in file.resolve(strict=True).parents, "Link outside bundle")
            else:
                check(not stat.S_ISLNK(mode), "Unexpected link " + name)
                check((mode & 0o111) == (file.stat().st_mode & 0o111), "Mode mismatch " + name)
                check(archive.read(name) == file.read_bytes(), "File mismatch " + name)
        return len(names)


def package():
    validate_product()
    STAGED.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        payload = Path(tmp) / "Payload"
        payload.mkdir()
        subprocess.run(["ditto", "--norsrc", str(APP), str(payload / "Runner.app")], check=True)
        subprocess.run(["ditto", "-c", "-k", "--norsrc", "--keepParent", "Payload", str(STAGED)],
                       cwd=tmp, check=True)


def verify():
    info = validate_product()
    subprocess.run(["unzip", "-tq", str(STAGED)], check=True)
    count = check_archive(STAGED, APP)
    digest = hashlib.sha256(STAGED.read_bytes()).hexdigest()
    report = {"device": "iPhoneOS", "arch": "arm64", "signed": False, "entries": count,
              "identifier": info["CFBundleIdentifier"], "version": info["CFBundleShortVersionString"],
              "build": info["CFBundleVersion"], "sha256": digest, "bytes": STAGED.stat().st_size}
    OUTPUT.mkdir(parents=True, exist_ok=True)
    (OUTPUT / (NAME + ".sha256")).write_text(f"{digest}  {NAME}\n")
    (OUTPUT / "verification.json").write_text(json.dumps(report, indent=2) + "\n")
    STAGED.replace(OUTPUT / NAME)
    print(json.dumps(report))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["package", "verify"])
    {"package": package, "verify": verify}[parser.parse_args().action]()
