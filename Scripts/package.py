"""Produce a clean Xcode archive and a Swift Playgrounds app from the same Swift and media files."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED, ZipInfo
import argparse
import plistlib
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "Verseway"
FAMILIES = ("NSLocationWhenInUseUsageDescription", "NSAppleMusicUsageDescription")
MANIFEST = """// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Verseway",
    platforms: [.iOS(.v17)],
    products: [
        .iOSApplication(
            name: "Verseway",
            targets: ["AppModule"],
            bundleIdentifier: "app.verseway.playground",
            displayVersion: "1.0",
            bundleVersion: "1",
            appIcon: .asset("AppIcon"),
            accentColor: .presetColor(.pink),
            supportedDeviceFamilies: [.pad, .phone],
            supportedInterfaceOrientations: [
                .portrait, .landscapeLeft, .landscapeRight, .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ],
            additionalInfoPlistContentFilePath: "AppInfo.plist"
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: "Verseway",
            resources: [.process("Media"), .process("Assets.xcassets"), .copy("PrivacyInfo.xcprivacy")]
        )
    ]
)
"""


def archive(dest, sources):
    with ZipFile(dest, "w", compression=ZIP_DEFLATED, compresslevel=9) as z:
        for name, data in sorted(sources.items()):
            assert not name.startswith("/") and ".." not in name.split("/")
            entry = ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
            entry.compress_type = ZIP_DEFLATED
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            z.writestr(entry, data)
    with ZipFile(dest) as z:
        assert z.testzip() is None
        assert set(sources) == set(z.namelist())
        for name, data in sources.items():
            assert z.read(name) == data
    print(f"Verified {len(sources)} files in {dest.name} ({dest.stat().st_size:,} bytes)")


def collect():
    paths = [p for p in APP.rglob("*") if p.is_file() and
             p.suffix in (".swift", ".png", ".m4a", ".xcprivacy", ".json") and
             not any(part.startswith(".") for part in p.relative_to(ROOT).parts)]
    shared = {p.relative_to(ROOT).as_posix(): p.read_bytes() for p in paths}
    assert sum(b"@main" in v for k, v in shared.items() if k.endswith(".swift")) == 1
    assert len([p for p in shared if p.endswith(".m4a")]) == 5
    pbx = ROOT / "Verseway.xcodeproj/project.pbxproj"
    project = pbx.read_text()
    for path in paths:
        if "Assets.xcassets" in path.parts:
            continue
        assert f"path = {path.name};" in project, path
    for scheme in (ROOT / "Verseway.xcodeproj/xcshareddata/xcschemes").glob("*.xcscheme"):
        for reference in ET.parse(scheme).iter("BuildableReference"):
            assert reference.get("BlueprintIdentifier") in project
    plist = plistlib.loads((ROOT / "Supporting/Info.plist").read_bytes())
    for k in FAMILIES:
        assert plist[k].strip()
    return shared, plist


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="output")
    opts = ap.parse_args()
    out = Path(opts.out)
    out.mkdir(parents=True, exist_ok=True)
    shared, plist = collect()
    files = [ROOT / "Supporting/Info.plist", ROOT / "Verseway.xcodeproj/project.pbxproj"]
    files += list((ROOT / "UITests").glob("*.swift"))
    files += list((ROOT / "Verseway.xcodeproj/xcshareddata/xcschemes").glob("*.xcscheme"))
    xcode = shared | {p.relative_to(ROOT).as_posix(): p.read_bytes() for p in files}
    play = shared | {"Package.swift": MANIFEST.encode(),
                     "AppInfo.plist": plistlib.dumps({key: plist[key] for key in FAMILIES})}
    archive(out / "Verseway-Xcode.zip", {"Verseway/" + k: v for k, v in xcode.items()})
    archive(out / "Verseway-iPad.zip", {"Verseway.swiftpm/" + k: v for k, v in play.items()})
    swift_files = [k for k in shared if k.endswith(".swift")]
    assert all(xcode[k] == play[k] for k in swift_files)
    print(f"Identical sources across both projects ({len(swift_files)} app Swift files)")


if __name__ == "__main__":
    main()
