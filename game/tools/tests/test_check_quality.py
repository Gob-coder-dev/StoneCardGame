import contextlib
import io
import json
import runpy
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[1]


class ExportChecks(unittest.TestCase):
    def test_requires_exact_boss_policies(self):
        check_export = runpy.run_path(str(TOOLS / "check_quality.py"))["check_export"]
        policy = "data/bosses/nerava.sspolicy"
        with tempfile.TemporaryDirectory() as temporary:
            project = Path(temporary)
            source = project / policy
            source.parent.mkdir(parents=True)
            source.write_bytes(b"policy")
            (project / "data/gods.json").write_text(
                json.dumps({"gods": [{"id": "nerava"}, {"id": "extension"}]}), encoding="utf-8"
            )
            catalog = "data/divine_catalog.json"
            (project / catalog).write_text(json.dumps({"pantheon": ["nerava"]}), encoding="utf-8")
            for content, include_catalog in ((None, True), (b"wrong bytes", True),
                                             (b"policy", False), (b"policy", True)):
                with self.subTest(content=content, catalog=include_catalog):
                    def export(*args):
                        with zipfile.ZipFile(project / "release.zip", "w") as archive:
                            archive.writestr("project.binary", b"project")
                            archive.writestr("rl_rules.sha256", b"0" * 64)
                            archive.writestr("lan_rules.sha256", b"0" * 64)
                            if include_catalog:
                                archive.write(project / catalog, catalog)
                            if content is not None:
                                archive.writestr(policy, content)
                        return subprocess.CompletedProcess(args, 0, stdout="", stderr="")

                    output = io.StringIO()
                    with patch.dict(
                        check_export.__globals__, {"PROJECT": project, "run_engine": export}
                    ), contextlib.redirect_stdout(output):
                        self.assertEqual(check_export("godot", project, 1), content == b"policy" and include_catalog)
                    if content != b"policy":
                        self.assertIn(policy, output.getvalue())
