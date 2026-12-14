import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which("nextflow"), "Nextflow is required")
class BuscoWorkflowTest(unittest.TestCase):
    def run_busco(self, status):
        with tempfile.TemporaryDirectory() as directory:
            workdir = Path(directory)
            (workdir / "sample.fasta").write_text(">contig\nACGT\n")
            (workdir / "augustus").mkdir()
            (workdir / "test.config").write_text("process.memory = '1 GB'\n")
            busco = workdir / "busco"
            busco.write_text(
                "#!/bin/bash\n"
                "set -eu\n"
                "if [ \"${1:-}\" = --version ]; then echo 'BUSCO 6.1.0'; exit; fi\n"
                "out=''\n"
                "mode=''\n"
                "while [ \"$#\" -gt 0 ]; do\n"
                "  case \"$1\" in --out) out=\"$2\"; shift 2 ;; --mode) mode=\"$2\"; shift 2 ;; *) shift ;; esac\n"
                "done\n"
                "test \"$mode\" = proteins\n"
                "test -f input_seqs/sample.fasta\n"
                "mkdir -p \"$out/sample/run_bacteria_odb10\" \"$out/logs\"\n"
                "printf 'Input\\tStatus\\n' > \"$out/batch_summary.txt\"\n"
                "printf 'sample\\t%s\\n' \"$BUSCO_TEST_STATUS\" >> \"$out/batch_summary.txt\"\n"
                "touch \"$out/logs/busco.log\"\n"
                "if [ \"$BUSCO_TEST_STATUS\" = 'Complete' ]; then\n"
                "  echo 'BUSCO version is: 6.1.0' > \"$out/sample/short_summary.test.txt\"\n"
                "  echo '{}' > \"$out/sample/short_summary.test.json\"\n"
                "fi\n"
            )
            busco.chmod(0o755)
            return subprocess.run(
                [
                    "nextflow", "run", str(ROOT / "tests/busco_workflow.nf"),
                    "--test_dir", str(workdir), "--mode", "proteins",
                    "-c", str(workdir / "test.config"),
                    "-work-dir", str(workdir / "work"),
                ],
                cwd=workdir,
                env={
                    **os.environ,
                    "PATH": f"{workdir}{os.pathsep}{os.environ['PATH']}",
                    "AUGUSTUS_CONFIG_PATH": str(workdir / "augustus"),
                    "BUSCO_TEST_STATUS": status,
                    "NXF_ANSI_LOG": "false",
                },
                text=True,
                capture_output=True,
                timeout=180,
            )

    def test_mode_summary_and_version(self):
        result = self.run_busco("Complete")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("BUSCO_VERSION_OK", result.stdout)
        self.assertIn("BUSCO_SUMMARY_OK", result.stdout)

    def test_failed_or_no_gene_results_fail_workflow(self):
        for status in ("Run failed; check logs", "No genes found"):
            with self.subTest(status=status):
                result = self.run_busco(status)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn("BUSCO failed for sample", result.stdout + result.stderr)
                self.assertIn(status, result.stdout + result.stderr)
