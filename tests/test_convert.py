# -*- coding: utf-8 -*-
"""转换工具回归测试：python -m unittest discover -s tests"""
import datetime
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'tools'))
import convert_to_excel as conv

SAMPLE = os.path.join(os.path.dirname(__file__), 'sample.lua')


class ConvertTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(SAMPLE, 'rb') as fh:
            cls.text = fh.read().decode('utf-8')
        cls.sheets = dict((key, rows) for key, _title, rows in conv.convert(cls.text))

    def test_sheets_present(self):
        self.assertEqual(sorted(self.sheets),
                         ['completed', 'events', 'incomplete', 'statistics'])

    def test_events_derived_from_incomplete(self):
        ev = self.sheets['events']
        self.assertEqual(len(ev), 2)  # 表头 + 1 条节日成就
        self.assertEqual(ev[1][3], '节日成就')

    def test_quoted_csv_field(self):
        self.assertEqual(self.sheets['completed'][1][10], '带,逗号的描述')

    def test_typed_cells(self):
        self.assertEqual(conv.convert_cell('10', 'num')[0], 10.0)
        self.assertAlmostEqual(conv.convert_cell('45.6', 'pct')[0], 0.456)
        self.assertAlmostEqual(conv.convert_cell('+1.2%', 'delta')[0], 0.012)
        self.assertEqual(conv.convert_cell('2026-12-01', 'date')[0],
                         datetime.date(2026, 12, 1))
        self.assertEqual(conv.convert_cell('1,234', 'num')[0], 1234.0)
        self.assertEqual(conv.convert_cell('不是数字', 'num')[0], '不是数字')

    def test_lua_escapes(self):
        self.assertEqual(conv.lua_strings(r'"a\tb\228\184\173"'), ['a\tb中'])

    def test_fields(self):
        self.assertEqual(conv.field(self.text, 'character'), '吴彦狙')
        self.assertEqual(conv.field(self.text, 'points'), '12345')


if __name__ == '__main__':
    unittest.main()
