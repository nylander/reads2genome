import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which("nextflow"), "Nextflow is required")
class QuastWorkflowTest(unittest.TestCase):
    def test_multiple_assemblies_without_reference(self):
        with tempfile.TemporaryDirectory() as directory:
            workdir = Path(directory)
            for sample in ("sample1", "sample2"):
                (workdir / f"{sample}.fasta").write_text(">contig\nACGT\n")

            quast = workdir / "quast.py"
            quast.write_text(
                "#!/bin/bash\n"
                "set -eu\n"
                "if [ \"${1:-}\" = --version ]; then\n"
                "  echo 'WARNING: optional dependency unavailable' >&2\n"
                "  echo 'QUAST v5.3.0'\n"
                "  exit\n"
                "fi\n"
                "test \"$1\" = --output-dir\n"
                "test -f \"${@: -1}\"\n"
                "for arg in \"$@\"; do case \"$arg\" in -r|--features) exit 1 ;; esac; done\n"
                "mkdir -p \"$2\"\n"
                "printf 'Assembly\\tcontigs\\n' > \"$2/report.tsv\"\n"
            )
            quast.chmod(0o755)
            multiqc = workdir / "multiqc"
            multiqc.write_text(
                "#!/bin/bash\n"
                "set -eu\n"
                "if [ \"${1:-}\" = --version ]; then echo 'multiqc 1.35'; exit; fi\n"
                "test \"$(find -L . -name report.tsv | wc -l)\" -eq 2\n"
                "mkdir multiqc_data\n"
                "touch multiqc_report.html\n"
            )
            multiqc.chmod(0o755)

            result = subprocess.run(
                [
                    "nextflow", "run", str(ROOT / "tests/quast_workflow.nf"),
                    "--test_dir", str(workdir), "-work-dir", str(workdir / "work"),
                ],
                cwd=workdir,
                env={**os.environ, "PATH": f"{workdir}{os.pathsep}{os.environ['PATH']}", "NXF_ANSI_LOG": "false"},
                text=True,
                capture_output=True,
                timeout=180,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("QUAST_VERSION_OK", result.stdout)
            self.assertIn("MULTIQC_REPORT_OK", result.stdout)
