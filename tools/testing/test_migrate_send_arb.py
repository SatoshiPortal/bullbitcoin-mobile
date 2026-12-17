import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from tools.migrate_send_arb import migrate


class SendArbMigrationTest(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.source = root / 'send'
        self.target = root / 'bull_ui'
        self.source.mkdir()
        self.target.mkdir()
        self.entries = {
            'en': {
                'demo': '{count, plural, =1{1 item} other{{count} items}}',
                '@demo': {'placeholders': {'count': {'type': 'int'}}},
            },
            'fr': {'sendRemaining': 'Solde restant'},
            'pt': {'demo': '{count, plural, one{{count} item} other{{count} itens}}'},
            'pt_BR': {'notMoved': 'Já fica aqui'},
            'hi': {'demo': '{count} मदें'},
            'hi_Latn': {'demo': '{count} item'},
        }
        for locale, catalog in self.entries.items():
            self._write(self.source, f'send_{locale}', catalog)

    def _write(self, directory, name, catalog):
        (directory / f'{name}.arb').write_text(
            json.dumps(catalog, ensure_ascii=False), encoding='utf-8'
        )

    def _read(self, locale):
        path = self.target / f'bull_ui_{locale}.arb'
        return json.loads(path.read_text(encoding='utf-8')) if path.exists() else {}

    def test_keeps_placeholders_missing_entries_and_regional_variants(self):
        keys = ['demo', 'sendRemaining']
        migrate(self.source, self.target, keys)
        migrate(self.source, self.target, keys, verify=True)
        for locale, catalog in self.entries.items():
            translated = self._read(locale)
            for key in [*keys, '@demo']:
                self.assertEqual(key in translated, key in catalog)
                self.assertEqual(translated.get(key), catalog.get(key))
            self.assertNotIn('notMoved', translated)

    def test_rejects_existing_target_values_with_changed_metadata(self):
        self._write(self.target, 'bull_ui_en', {
            'demo': self.entries['en']['demo'],
            '@demo': {'placeholders': {'count': {'type': 'String'}}},
        })
        with self.assertRaisesRegex(ValueError, '@demo differs'):
            migrate(self.source, self.target, ['demo'])
        self.assertFalse((self.target / 'bull_ui_hi.arb').exists())

    def test_rejects_a_filled_in_missing_translation(self):
        self._write(self.target, 'bull_ui_pt_BR', {'demo': 'unexpected'})
        with self.assertRaisesRegex(ValueError, 'pt_BR: existing demo differs'):
            migrate(self.source, self.target, ['demo'])

    def test_verification_detects_a_missing_translation_without_writing(self):
        with self.assertRaisesRegex(ValueError, 'en: demo was lost'):
            migrate(self.source, self.target, ['demo'], verify=True)
        self.assertFalse(list(self.target.glob('*.arb')))
