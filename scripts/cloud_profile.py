"""Gets the macOS profile that lets Deep Work use iCloud, and leaves it where `build.sh` picks it up. It lasts a year.

Xcode only makes one for a project, so this gives it an empty one with the same id and entitlements. With --register it asks Apple:
it needs the account signed in to Xcode, or APPLE_KEY_ID and APPLE_ISSUER for a key in ~/.appstoreconnect/private_keys, and registers this Mac, the App ID and the iCloud container (which can never be deleted), so
only when Ángel asks. Without it, it only checks that the empty project compiles.
"""
import argparse
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
from native_app_build import BUNDLE_ID, PROFILE, TEAM, cloud_entitlements

PROJECT = Path(__file__).resolve().parents[1]
XCODEPROJ = '''// !$*UTF8*$!
{ archiveVersion = 1; classes = { }; objectVersion = 77; rootObject = A0; objects = {
A0 = { isa = PBXProject; buildConfigurationList = A1; mainGroup = A2; productRefGroup = A2; targets = ( A3, ); attributes = { }; compatibilityVersion = "Xcode 16.0"; developmentRegion = es; knownRegions = ( es, ); };
A1 = { isa = XCConfigurationList; buildConfigurations = ( B1, ); defaultConfigurationName = Release; };
B1 = { isa = XCBuildConfiguration; name = Release; buildSettings = { SDKROOT = macosx; MACOSX_DEPLOYMENT_TARGET = 14.0; }; };
A2 = { isa = PBXGroup; children = ( A4, A5, ); sourceTree = "<group>"; };
A3 = { isa = PBXNativeTarget; name = Profile; productName = Profile; productType = "com.apple.product-type.application"; productReference = A5; buildConfigurationList = A6; buildPhases = ( A7, ); buildRules = ( ); dependencies = ( ); };
A4 = { isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = main.swift; sourceTree = "<group>"; };
A5 = { isa = PBXFileReference; explicitFileType = wrapper.application; path = Profile.app; sourceTree = BUILT_PRODUCTS_DIR; };
A6 = { isa = XCConfigurationList; buildConfigurations = ( B2, ); defaultConfigurationName = Release; };
B2 = { isa = XCBuildConfiguration; name = Release; buildSettings = { PRODUCT_NAME = Profile; PRODUCT_BUNDLE_IDENTIFIER = "%s"; GENERATE_INFOPLIST_FILE = YES; SWIFT_VERSION = 5.0; CODE_SIGN_STYLE = Automatic; CODE_SIGN_IDENTITY = "Apple Development"; DEVELOPMENT_TEAM = %s; CODE_SIGN_ENTITLEMENTS = Cloud.entitlements; }; };
A7 = { isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ( A8, ); };
A8 = { isa = PBXBuildFile; fileRef = A4; };
}; }
''' % (BUNDLE_ID, TEAM)

def account():
    key = os.environ.get('APPLE_KEY_ID')
    if not key: return []
    path = Path.home() / f'.appstoreconnect/private_keys/AuthKey_{key}.p8'
    return ['-authenticationKeyPath', str(path), '-authenticationKeyID', key, '-authenticationKeyIssuerID', os.environ['APPLE_ISSUER']]


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--register', action='store_true')
    register = parser.parse_args().register
    with tempfile.TemporaryDirectory() as name:
        folder = Path(name)
        (folder / 'Profile.xcodeproj').mkdir()
        (folder / 'Profile.xcodeproj/project.pbxproj').write_text(XCODEPROJ)
        (folder / 'main.swift').write_text('')
        shutil.copyfile(PROJECT / 'native-entry/Cloud.entitlements', folder / 'Cloud.entitlements')
        result = subprocess.run(['xcodebuild', '-quiet', '-project', str(folder / 'Profile.xcodeproj'), '-target', 'Profile', '-configuration', 'Release',
                                 f'SYMROOT={folder}/out', f'OBJROOT={folder}/obj',
                                 *(['-allowProvisioningUpdates', '-allowProvisioningDeviceRegistration', *account()] if register else ['CODE_SIGNING_ALLOWED=NO'])],
                                cwd=folder, capture_output=True, text=True)
        if result.returncode: sys.exit((result.stdout + result.stderr)[-3000:])
        if not register:
            print('the empty project compiles; --register asks Apple for the profile')
            sys.exit()
        profile = folder / 'out/Release/Profile.app/Contents/embedded.provisionprofile'
        cloud_entitlements(PROJECT, profile)
        PROFILE.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(profile, PROFILE)
    print(f'{PROFILE} ready: build.sh now signs with iCloud')
