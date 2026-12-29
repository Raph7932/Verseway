"""Inspect the unmodified unsigned arm64 app archive before sharing a build."""
from pathlib import Path, PurePosixPath
import hashlib
import plistlib
import struct
import sys
from zipfile import ZipFile

def check(ipa):
    app = 'Payload/Verseway.app/'
    with ZipFile(ipa) as package:
        files = package.namelist()
        assert package.testzip() is None, "Invalid ZIP"
        assert len(files) == len(set(files)), "Duplicate ZIP entry"
        assert all(p.startswith("Payload/") and ".." not in PurePosixPath(p).parts for p in files)
        assert not any(s in p for s in (".p12", ".p8", "mobileprovision", ".entitlements", "xcuserdata", "__MACOSX") for p in files)
        meta = plistlib.loads(package.read(app + 'Info.plist'))
        assert meta["CFBundleIdentifier"] == "app.verseway.ios"
        assert meta["CFBundleExecutable"] == "Verseway"
        assert meta["CFBundleSupportedPlatforms"] == ["iPhoneOS"], "Simulator build"
        assert set(meta["UIDeviceFamily"]) == {1, 2}, "Expected both iPhone and iPad support"
        assert "NSLocationWhenInUseUsageDescription" in meta and "NSAppleMusicUsageDescription" in meta
        assert "NSLocationAlwaysAndWhenInUseUsageDescription" not in meta
        assert not meta.get("UIBackgroundModes")
        assert meta["MinimumOSVersion"].startswith("17.")
        contents = package.read(app + meta["CFBundleExecutable"])
        magic, cpu, _, kind, ncmds, _, _, _ = struct.unpack_from("<8I", contents)
        assert magic == 0xFEEDFACF and cpu == 0x0100000C and kind == 2, "Expected arm64 device executable"
        offset = 32
        target = None
        for _ in range(ncmds):
            command, length = struct.unpack_from("<II", contents, offset)
            if command == 0x32:
                platform, minimum, sdk = struct.unpack_from("<III", contents, offset + 8)
                target = (platform, minimum >> 16, sdk >> 16)
            assert length >= 8 and offset + length <= len(contents)
            offset += length
        assert target and target[0:2] == (2, 17), target
        media = Path(__file__).resolve().parent.parent/'Verseway'/'Media'
        for song in sorted(media.glob('*.m4a')):
            assert package.read(app + song.name) == song.read_bytes(), song.name
        assert len([s for s in files if s.endswith(".m4a")]) == 5
        for name in ('Car.png', 'Covers.png', 'Assets.car', 'PrivacyInfo.xcprivacy'):
            assert len(package.read(app + name)) > 100, name
        privacy = plistlib.loads(package.read(app+'PrivacyInfo.xcprivacy'))
        assert not privacy["NSPrivacyTracking"]
        print(f"Verified {meta['CFBundleDisplayName']} {meta['CFBundleShortVersionString']} ({meta['CFBundleVersion']})")
        print(f"arm64 / iPhoneOS / iPhone + iPad / iOS {meta['MinimumOSVersion']} / SDK {meta['DTSDKName']}")
        print(f"{len(files)} entries / {len(contents):,} executable bytes / 5 matching original tracks")
        print("SHA-256",hashlib.sha256(ipa.read_bytes()).hexdigest())

if __name__ == "__main__":
    check(Path(sys.argv[1]))
