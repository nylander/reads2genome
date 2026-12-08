import os
from pathlib import Path
import subprocess
import tempfile
import textwrap
import unittest

import yaml


class QuastVersionsTest(unittest.TestCase):
    def test_version_yaml(self):
        module = Path(__file__).resolve().parents[1] / "modules/nf-core/quast/main.nf"
        body = module.read_text().split("cat <<-END_VERSIONS > versions.yml", 1)[1].split("END_VERSIONS", 1)[0]
        script = "cat <<-END_VERSIONS > versions.yml" + textwrap.dedent(body).rstrip() + "\nEND_VERSIONS\n"
        script = script.replace("${task.process}", "WORKFLOW:QUAST").replace("\\$", "$")

        for stdout, stderr, expected in [
            ("QUAST v5.2.0\n", "", "5.2.0"),
            ("QUAST v5.3.0\n", "WARNING: optional dependency unavailable\n", "5.3.0"),
            ("WARNING: optional dependency unavailable\nQUAST v5.3.0 build 123\n", "", "5.3.0"),
        ]:
            with self.subTest(stdout=stdout, stderr=stderr), tempfile.TemporaryDirectory() as workdir:
                workdir = Path(workdir)
                executable = workdir / "quast.py"
                executable.write_text('#!/bin/sh\nprintf "%s" "$QUAST_STDOUT"\nprintf "%s" "$QUAST_STDERR" >&2\n')
                executable.chmod(0o755)
                subprocess.run(
                    ["bash", "-euo", "pipefail", "-c", script],
                    cwd=workdir,
                    env={
                        **os.environ,
                        "PATH": f"{workdir}{os.pathsep}{os.environ['PATH']}",
                        "QUAST_STDOUT": stdout,
                        "QUAST_STDERR": stderr,
                    },
                    check=True,
                    capture_output=True,
                    text=True,
                )
                collated = (
                    '"WORKFLOW:INPUT_CHECK":\n    python: 3.9.5\n'
                    + (workdir / "versions.yml").read_text()
                    + '"WORKFLOW:BUSCO":\n    busco: 5.4.3\n'
                )
                self.assertEqual(
                    yaml.load(collated, Loader=yaml.BaseLoader),
                    {
                        "WORKFLOW:INPUT_CHECK": {"python": "3.9.5"},
                        "WORKFLOW:QUAST": {"quast": expected},
                        "WORKFLOW:BUSCO": {"busco": "5.4.3"},
                    },
                )
