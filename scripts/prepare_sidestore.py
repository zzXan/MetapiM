"""Embed App Group declarations in the IPA for SideStore to read and re-sign."""
import pathlib
import plistlib
import subprocess
import sys


APP_GROUP = 'group.com.zzxan.metapim'
GROUP_KEY = 'com.apple.security.application-groups'
CODESIGN = '/usr/bin/codesign'


def prepare(app, ios):
    targets = (
        (app / 'PlugIns/MetapiMWidget.appex', ios / 'MetapiMWidget/Widget.entitlements'),
        (app, ios / 'Runner/Runner.entitlements'),
    )
    for bundle, entitlements in targets:
        subprocess.run([
            CODESIGN, '--force', '--sign', '-', '--timestamp=none',
            '--generate-entitlement-der', '--entitlements', str(entitlements), str(bundle),
        ], check=True)
    for bundle, _ in targets:
        output = subprocess.run([
            CODESIGN, '-d', '--entitlements', ':-', str(bundle),
        ], check=True, stdout=subprocess.PIPE).stdout
        if not output or plistlib.loads(output).get(GROUP_KEY) != [APP_GROUP]:
            raise ValueError(f'{bundle.name}: embedded App Group must be {APP_GROUP}')
        print(f'{bundle.name}: embedded App Group verified ({APP_GROUP})')


if __name__ == '__main__':
    prepare(pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]))
