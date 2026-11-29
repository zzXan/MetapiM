import importlib.util
import pathlib
import plistlib
import unittest
from unittest.mock import patch, Mock

spec = importlib.util.spec_from_file_location('prepare_sidestore', pathlib.Path(__file__).resolve().parents[1] / 'scripts/prepare_sidestore.py')
signing = importlib.util.module_from_spec(spec)
spec.loader.exec_module(signing)


class SideStorePackagingTests(unittest.TestCase):
    app = pathlib.Path('Payload/MetapiM.app')
    widget = app / 'PlugIns/MetapiMWidget.appex'
    group = {'com.apple.security.application-groups': ['group.com.zzxan.metapim']}

    @patch.object(signing.subprocess, 'run')
    def test_signs_extension_first_and_checks_each_signature(self, run):
        run.return_value = Mock(stdout=plistlib.dumps(self.group))
        signing.prepare(self.app, pathlib.Path('ios'))
        commands = [call.args[0] for call in run.call_args_list]
        self.assertEqual(commands[0], ['/usr/bin/codesign', '--force', '--sign', '-', '--timestamp=none', '--generate-entitlement-der', '--entitlements', 'ios/MetapiMWidget/Widget.entitlements', str(self.widget)])
        self.assertEqual(commands[1][-3:], ['--entitlements', 'ios/Runner/Runner.entitlements', str(self.app)])
        self.assertEqual(commands[2][-1], str(self.widget))
        self.assertEqual(commands[3][-1], str(self.app))

    @patch.object(signing.subprocess, 'run')
    def test_rejects_either_bundle_with_wrong_group(self, run):
        for index, bundle in enumerate((self.widget, self.app)):
            checks = [self.group, self.group]
            checks[index] = {'com.apple.security.application-groups': []}
            run.side_effect = [Mock(), Mock(), *(Mock(stdout=plistlib.dumps(p)) for p in checks)]
            with self.assertRaisesRegex(ValueError, bundle.name):
                signing.prepare(self.app, pathlib.Path('ios'))


if __name__ == '__main__':
    unittest.main()
