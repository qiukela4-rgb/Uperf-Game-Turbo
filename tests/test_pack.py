#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""项目回归测试（标准库 unittest）。运行：python tests/test_pack.py"""
import json
import os
import subprocess
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))

import validate_configs  # noqa: E402


class TestConfigs(unittest.TestCase):
    def test_all_json_parse(self):
        import glob
        files = glob.glob(os.path.join(ROOT, "config", "*.json")) + \
            glob.glob(os.path.join(ROOT, "magisk", "config", "*.json"))
        for f in files:
            with self.subTest(file=f):
                with open(f, encoding="utf-8") as fh:
                    json.load(fh)

    def test_sdm210_structure(self):
        path = os.path.join(ROOT, "magisk", "config", "sdm210.json")
        with open(path, encoding="utf-8") as fh:
            d = json.load(fh)
        self.assertEqual(set(d), {"meta", "modules", "initials", "presets"})
        self.assertEqual(set(d["modules"]),
                         {"switcher", "atrace", "log", "input", "sfanalysis",
                          "cpu", "sysfs", "sched"})
        self.assertEqual(set(d["presets"]), {"fast", "powersave", "performance", "balance"})

    def test_mtd8300_meta(self):
        path = os.path.join(ROOT, "magisk", "config", "mtd8300.json")
        with open(path, encoding="utf-8") as fh:
            d = json.load(fh)
        self.assertIn("Dimensity 8300", d["meta"]["name"])

    def test_perapp_default_balance(self):
        path = os.path.join(ROOT, "magisk", "config", "perapp_powermode.txt")
        with open(path, encoding="utf-8") as fh:
            lines = [l.strip() for l in fh
                     if l.strip() and not l.strip().startswith("#")]
        self.assertIn("* balance", lines)

    def test_validator_passes(self):
        rc = subprocess.call([sys.executable, os.path.join(ROOT, "tools", "validate_configs.py")])
        self.assertEqual(rc, 0)


class TestScripts(unittest.TestCase):
    def test_bash_syntax(self):
        import glob
        files = glob.glob(os.path.join(ROOT, "magisk", "*.sh")) + \
            glob.glob(os.path.join(ROOT, "magisk", "script", "*.sh")) + \
            glob.glob(os.path.join(ROOT, "tests", "*.sh"))
        for f in files:
            with self.subTest(file=f):
                rc = subprocess.call(["bash", "-n", f])
                self.assertEqual(rc, 0)

    def test_shell_functions(self):
        rc = subprocess.call(["bash", os.path.join(ROOT, "tests", "test_shell_functions.sh")])
        self.assertEqual(rc, 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)