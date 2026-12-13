"""Validate the payload independently using only Python 3."""
import hashlib
import pathlib
import plistlib
import struct
import sys
import zipfile

archive = pathlib.Path(sys.argv[1])
with zipfile.ZipFile(archive) as ipa:
    assert ipa.testzip() is None
    prefix = "Payload/FashionEye.app/"
    names = ipa.namelist()
    assert all(n == 'Payload/' or n.startswith(prefix) for n in names)
    assert not any('embedded.mobileprovision' in n or '_CodeSignature/' in n for n in names)
    info = plistlib.loads(ipa.read(prefix + 'Info.plist'))
    assert info['CFBundleIdentifier'] == 'com.fashioneye.wardrobe'
    assert info['CFBundlePackageType'] == 'APPL'
    assert info['NSCameraUsageDescription']
    assert info['CFBundleSupportedPlatforms'] == ['iPhoneOS']
    assert 1 in info['UIDeviceFamily']
    assert info['CFBundleIcons']['CFBundlePrimaryIcon']['CFBundleIconName'] == 'AppIcon'
    assert prefix + 'Assets.car' in names
    exe = prefix + info['CFBundleExecutable']
    assert (ipa.getinfo(exe).external_attr >> 16) & 0o111
    binary = ipa.read(exe)
    magic, cpu, _, kind, count = struct.unpack_from('<5I', binary)
    assert (magic, cpu, kind) == (0xfeedfacf, 0x100000c, 2)
    offset = 32
    platform = None
    for _ in range(count):
        cmd, size = struct.unpack_from('<II', binary, offset)
        assert cmd != 0x1d, "LC_CODE_SIGNATURE present"
        if cmd == 0x32:
            platform = struct.unpack_from('<I', binary, offset + 8)[0]
        offset += size
    assert platform == 2, "Not a device iOS executable"
    print(info['CFBundleIdentifier'], info['CFBundleShortVersionString'], 'build', info['CFBundleVersion'])
    print('Minimum OS', info['MinimumOSVersion'], 'SDK', info['DTSDKName'])
    print('Unsigned arm64 iOS app, executable, icon and privacy metadata verified')
    print(hashlib.sha256(archive.read_bytes()).hexdigest(), archive.name)
