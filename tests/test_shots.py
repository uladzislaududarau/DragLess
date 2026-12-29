"""Run on a Mac: python3 -m unittest discover tests"""
import contextlib
import importlib.util
import io
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True
SCRIPT = Path(__file__).parents[1] / "skills" / "sc" / "scripts" / "shots.py"
spec = importlib.util.spec_from_file_location("shots", SCRIPT)
shots = importlib.util.module_from_spec(spec)
spec.loader.exec_module(shots)

MARK = shots.MARK.decode()


class ShotsTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.desk = Path(tmp.name) / "desk"
        self.links = Path(tmp.name) / "links"
        self.desk.mkdir()
        for name, value in [("folder", lambda: self.desk), ("LINK_DIRS", [self.links]),
                            ("wait_for_saving", lambda: True)]:
            patch = mock.patch.object(shots, name, value)
            patch.start()
            self.addCleanup(patch.stop)

    def shot(self, name, taken=None, marked=True):
        p = self.desk / name
        p.write_bytes(name.encode())
        if marked:
            subprocess.run(["xattr", "-w", MARK, "1", str(p)], check=True)
        if taken:  # moving mtime before the birth time moves the birth time too
            os.utime(p, (taken, taken))
        return p

    def run_script(self, *count):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            shots.main(*count)
        return out.getvalue().splitlines()

    def opened(self, *count):
        return [Path(line.split(". ", 1)[1].split(" (")[0]).read_text()
                for line in self.run_script(*count) if line[0].isdigit()]

    def test_newest_first_and_only_screenshots(self):
        self.shot("old.png", 1_700_000_000)
        self.shot("Снимок экрана\u00a0— 1.png", 1_700_000_100)
        self.shot("photo.png", marked=False)
        self.shot("recording.mov")
        self.assertEqual(self.opened(), ["Снимок экрана\u00a0— 1.png", "old.png"])

    def test_ten_by_default_and_any_number_on_request(self):
        for i in range(30):
            self.shot(f"{i}.png", 1_700_000_000 + i)
        newest = [f"{i}.png" for i in range(29, -1, -1)]
        self.assertEqual(self.opened(), newest[:10])
        self.assertIn("Shown: 10 of 30.", self.run_script()[-1])
        self.assertEqual(self.opened(25), newest[:25])
        self.assertEqual(self.opened(500), newest)

    def test_number_from_the_command_line(self):
        for bad in ("", "abc", "-5", "3; ls"):
            r = subprocess.run([sys.executable, str(SCRIPT), bad], capture_output=True, text=True,
                               env={**os.environ, "HOME": str(self.desk)})
            self.assertEqual(r.returncode, 0, r.stderr)

    def test_renamed_screenshot_still_opens(self):
        p = self.shot("before.png")
        self.opened()
        p.rename(self.desk / "after.png")
        self.assertEqual(self.opened(), ["before.png"])  # contents, not the name

    def test_cleanup_touches_only_own_links(self):
        p = self.shot("a.png")
        self.shot("b.png")
        self.run_script()
        (self.links / "notes.txt").write_text("not ours")
        (self.links / "folder").mkdir()
        p.unlink()
        self.assertEqual(len(self.opened()), 1)
        self.assertEqual(len(list(self.links.iterdir())), 3)

    def test_broken_heic_does_not_stop_the_rest(self):
        self.shot("bad.heic", 1_700_000_100)
        self.shot("good.png", 1_700_000_000)
        self.assertEqual(self.opened(), ["bad.heic", "good.png"])

    def test_empty_folder(self):
        self.assertIn("No screenshots", self.run_script()[0])


if __name__ == "__main__":
    unittest.main()
