import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import pi_update as u


def package(v):
    return dict(tag_name="pi-v"+v, draft=False, prerelease=False, assets=[
        dict(name="pi-app-"+v+".tar.gz", digest="sha256:"+"1"*64, state="uploaded")])


class UpdateTest(unittest.TestCase):
    def test_releases(self):
        self.assertIsNone(u.latest([{**package("2.0.0"), "draft": True},
                                    {**package("3.0.0"), "prerelease": True},
                                    {**package("4.0.0"), "assets": []}]))
        self.assertEqual(u.latest([package("0.10.0"), package("0.9.0")])["version"], "0.10.0")

    def test_digest(self):
        with patch.object(u, "get", return_value=b"wrong"), self.assertRaisesRegex(ValueError, "checksum"):
            u.install(u.latest([package("0.6.0")]), "0.5.0", {})

    def test_restore(self):
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            (d/"live").mkdir()
            (d/"live"/"old").touch()
            (d/"stage").mkdir()
            with patch.object(u, "LIVE", d/"live"), patch.object(u, "restart", side_effect=[RuntimeError, None]) as restart:
                with self.assertRaises(RuntimeError):
                    u.switch(d/"stage", "0.5.0", "0.6.0", d/"backup")
                self.assertTrue((d/"live"/"old").exists())
                self.assertEqual(restart.call_count, 2)


if __name__ == "__main__":
    unittest.main()
