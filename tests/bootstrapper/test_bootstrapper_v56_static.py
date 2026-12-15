import hashlib
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

class BootstrapperV56StaticTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.manifest = json.loads((ROOT / 'release-manifest.json').read_text())
        cls.installer = (ROOT / 'Bootstrapper/Installer.luau').read_text()
        cls.transaction = (ROOT / 'Bootstrapper/Transaction.luau').read_text()
        cls.entry = (ROOT / 'Bootstrapper/Entry.luau').read_text()
        cls.gui = (ROOT / 'Bootstrapper/GUI.luau').read_text()
        cls.bundle = (ROOT / 'bootstrapper.luau').read_text()

    def test_release_manifest_identity_and_schema(self):
        self.assertEqual(self.manifest['schema'], 1)
        self.assertEqual(self.manifest['product'], 'Jkrouzt Hub V2')
        self.assertEqual(self.manifest['version'], '2.24.5')
        self.assertEqual(self.manifest['bootstrapperVersion'], '5.6.0')
        self.assertEqual(self.manifest['entrypoint'], 'Jkrouzt.bundle.luau')
        self.assertGreater(len(self.manifest['files']), 700)

    def test_manifest_paths_urls_and_hashes(self):
        seen = set()
        for item in self.manifest['files']:
            path = item['path']
            self.assertNotIn(path, seen)
            seen.add(path)
            self.assertFalse(path.startswith('/'))
            self.assertTrue(path == 'Jkrouzt.bundle.luau' or path.startswith('Assets/') or path.startswith('BootstrapperAssets/'))
            self.assertNotIn('..', path.split('/'))
            self.assertTrue(item['url'].startswith('https://'))
            self.assertRegex(item['sha256'], r'^[0-9a-f]{64}$')
            local = ROOT / path
            self.assertTrue(local.is_file(), path)
            data = local.read_bytes()
            self.assertEqual(len(data), item['bytes'], path)
            self.assertEqual(hashlib.sha256(data).hexdigest(), item['sha256'], path)

    def test_installer_requires_live_capabilities_and_real_verification(self):
        for token in ['caps.http', 'caps.installation', 'caps.hash', 'caps.delete', 'Integrity.verify', 'Transaction.recover', 'transaction:commit']:
            self.assertIn(token, self.installer)
        self.assertNotIn('PreviewMode', self.gui)
        self.assertNotIn('PREVIEW ONLY', self.gui)
        self.assertNotIn('SimulateProgress', self.gui)

    def test_transaction_journal_and_rollback(self):
        for token in ['saveJournal', 'Transaction.recover', 'backedUp', 'created', 'rollback', 'self.env:remove', 'validTransactionPath', 'recovery journal contains an unsafe path']:
            self.assertIn(token, self.transaction)

    def test_real_ui_callbacks_are_connected(self):
        self.assertIn('ui.OnInstallRequested', self.entry)
        self.assertIn('ui.OnUpdateRequested', self.entry)
        self.assertIn('installer:run(kind', self.entry)
        self.assertIn('controller:CompleteInstall(installer.releases:getInstalledVersion()', self.entry)
        self.assertIn('retryReleaseCheck', self.entry)

    def test_standalone_bundle_contains_every_module(self):
        for module in ['Environment','HttpClient','Manifest','Integrity','Downloader','Transaction','ReleaseManager','Installer','GUI','Entry']:
            self.assertIn(f'Modules["{module}"]', self.bundle)
        self.assertIn('return ctx.Require("Entry")', self.bundle)

    def test_manifest_is_confined_to_managed_paths(self):
        source = (ROOT / 'Bootstrapper/Manifest.luau').read_text()
        self.assertIn('manifest path is outside managed runtime directories', source)
        self.assertIn('entrypoint is not the approved runtime bundle', source)

if __name__ == '__main__':
    unittest.main(verbosity=2)
