"""Offline release checks. Never contact GitHub."""
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import publish


class PublishTest(unittest.TestCase):
    def test_local_package(self):
        with patch("sys.argv", ["publish.py", "package", "--build-dir", "local"]), \
                patch.object(publish, "prepare_assets", return_value=[]) as prepare, \
                patch.object(publish, "run") as run, patch.object(publish, "api") as api:
            publish.main()
            prepare.assert_called_once_with(unittest.mock.ANY, Path("local"))
            run.assert_not_called()
            api.assert_not_called()

    def test_existing_tag(self):
        with patch.object(publish, "api", return_value=[{"ref": "refs/tags/v1.2.3"}]):
            with self.assertRaisesRegex(ValueError, "Tag"):
                publish.check_available("v1.2.3")

    def test_existing_draft(self):
        with patch.object(publish, "api", return_value=[]), patch.object(
                publish, "run", return_value="v1.2.2\nv1.2.3"):
            with self.assertRaisesRegex(ValueError, "draft"):
                publish.check_available("v1.2.3")

    def test_remote_changed(self):
        with patch.object(publish, "run", side_effect=["main", "", "abc"]), patch.object(
                publish, "api", return_value={"sha": "def"}):
            with self.assertRaisesRegex(ValueError, "HEAD"):
                publish.check_source("abc")

    def test_assets(self):
        publish.BUILD.mkdir(parents=True, exist_ok=True)
        with TemporaryDirectory(dir=publish.BUILD) as tmp, patch.object(publish, "BUILD", Path(tmp)):
            wheel = Path(tmp) / "dist" / f"grhsim-1.2.3-{publish.PLATFORM}.whl"
            report = Path(tmp) / "audit" / (wheel.name + ".json")
            wheel.parent.mkdir()
            report.parent.mkdir()
            wheel.write_bytes(b"test wheel")
            report.write_text(json.dumps({"wheel": wheel.name, "tags": [publish.PLATFORM],
                                          "sha256": publish.digest(wheel), "errors": []}))
            files = publish.prepare_assets("1.2.3")
            self.assertEqual([f.name for f in files], [wheel.name, "wheel-audit.json", "SHA256SUMS"])
            assets = [{"name": f.name, "digest": "sha256:" + publish.digest(f),
                       "state": "uploaded"} for f in files]
            release = {"tag_name": "v1.2.3", "target_commitish": "abc", "draft": True,
                       "prerelease": False, "assets": assets}
            publish.verify(release, "v1.2.3", "abc", files, True)
            assets[0]["digest"] = "wrong"
            with self.assertRaisesRegex(ValueError, "digest"):
                publish.verify(release, "v1.2.3", "abc", files, True)
            wheel.write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "audit"):
                publish.prepare_assets("1.2.3")


if __name__ == "__main__":
    unittest.main()
