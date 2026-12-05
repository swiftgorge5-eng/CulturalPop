import json
import os
from pathlib import Path
import unittest
from unittest.mock import MagicMock, patch
from cloud import catalog_store

CATALOG = Path(__file__).resolve().parents[1] / 'knowledge/catalog.json'


class CatalogStoreTests(unittest.TestCase):
    def test_local_mode_never_opens_database(self):
        with patch.dict(os.environ, {}, clear=True), patch.object(catalog_store, 'connect') as connection:
            self.assertEqual(catalog_store.load_catalog(CATALOG)['version'], '2026-12-02')
            connection.assert_not_called()

    def test_database_catalog_is_read_with_bound_version(self):
        connection = MagicMock()
        cursor = connection.return_value.__enter__.return_value.cursor.return_value.__enter__.return_value
        cursor.fetchone.return_value = (CATALOG.read_text(),)
        with patch.dict(os.environ, {'CULTURALPOP_CATALOG_SOURCE': 'rds'}, clear=True), patch.object(catalog_store, 'connect', connection):
            self.assertEqual(catalog_store.load_catalog(CATALOG), json.loads(CATALOG.read_text()))
        self.assertEqual(cursor.execute.call_args.args[1], ('2026-12-02',))

    def test_rds_failure_or_unreviewed_content_never_falls_back(self):
        with patch.dict(os.environ, {'CULTURALPOP_CATALOG_SOURCE': 'rds'}, clear=True), patch.object(catalog_store, 'connect', side_effect=RuntimeError('unavailable')):
            with self.assertRaises(RuntimeError):
                catalog_store.load_catalog(CATALOG)
        connection = MagicMock()
        connection.return_value.__enter__.return_value.cursor.return_value.__enter__.return_value.fetchone.return_value = ('{}',)
        with patch.dict(os.environ, {'CULTURALPOP_CATALOG_SOURCE': 'rds'}, clear=True), patch.object(catalog_store, 'connect', connection):
            with self.assertRaises(RuntimeError):
                catalog_store.load_catalog(CATALOG)
