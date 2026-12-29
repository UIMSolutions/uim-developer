import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("release_graph", Path(__file__).with_name("check-release-graph.py"))
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class ReleaseGraphTests(unittest.TestCase):
    def setUp(self):
        self.packages = []
        for family, (version, subpackages) in gate.EXPECTED.items():
            for name in [family] + [family + ":" + n for n in subpackages.split()]:
                self.packages.append({"name": name, "version": version})

    def test_exact(self):
        gate.check_graph({"packages": self.packages})

    def test_reject_invalid(self):
        for packages in (
            self.packages[1:],
            self.packages + self.packages[:1],
            [dict(p, version="0.2.0") if p["name"].startswith("uim-foundation") else p for p in self.packages],
            [dict(p, version="26.12.4-rc.1") if p["name"].startswith("uim-framework") else p for p in self.packages],
        ):
            with self.subTest(packages=packages), self.assertRaises(ValueError):
                gate.check_graph({"packages": packages})
