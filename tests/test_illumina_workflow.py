import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which("nextflow"), "Nextflow is required")
class IlluminaWorkflowTest(unittest.TestCase):
    def test_spades_and_mapping_versions(self):
        with tempfile.TemporaryDirectory() as directory:
            workdir = Path(directory)
            for name in ("sample_R1.fastq.gz", "sample_R2.fastq.gz"):
                (workdir / name).touch()
            (workdir / "samples.csv").write_text(
                "sample,fastq_1,fastq_2\n"
                f"sample,{workdir / 'sample_R1.fastq.gz'},{workdir / 'sample_R2.fastq.gz'}\n"
            )
            (workdir / "test.config").write_text(
                "process.resourceLimits = [cpus: 2, memory: '2 GB']\n"
            )
            commands = {
                "fastp": "echo 'fastp 1.4.0'",
                "spades.py": "echo 'SPAdes genome assembler v4.3.0'",
                "minimap2": "echo 2.30",
                "samtools": "echo 'samtools 1.25'",
                "quast.py": "echo 'QUAST v5.3.0'",
                "multiqc": "echo 'multiqc 1.35'",
                "busco": (
                    "if [ \"${1:-}\" = --version ]; then echo 'BUSCO 6.1.0'; exit; fi\n"
                    "mkdir -p sample-bacteria_odb10-busco/run\n"
                    "touch sample-bacteria_odb10-busco/batch_summary.txt\n"
                    "touch sample-bacteria_odb10-busco/run/short_summary.test.{json,txt}"
                ),
            }
            for name, body in commands.items():
                command = workdir / name
                command.write_text(f"#!/bin/bash\nset -eu\n{body}\n")
                command.chmod(0o755)
            (workdir / "augustus").mkdir()

            result = subprocess.run(
                [
                    "nextflow", "run", str(ROOT), "-stub-run",
                    "-c", str(workdir / "test.config"),
                    "-work-dir", str(workdir / "work"),
                    "--input", str(workdir / "samples.csv"),
                    "--platform", "illumina", "--lineage", "bacteria_odb10",
                    "--outdir", str(workdir / "results"),
                    "--validate_params", "false",
                ],
                cwd=workdir,
                env={
                    **os.environ,
                    "PATH": f"{workdir}{os.pathsep}{os.environ['PATH']}",
                    "AUGUSTUS_CONFIG_PATH": str(workdir / "augustus"),
                    "NXF_ANSI_LOG": "false",
                    "NXF_SYNTAX_PARSER": "v1",
                },
                text=True,
                capture_output=True,
                timeout=180,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            versions_files = {path.resolve() for path in (workdir / "work").rglob("collated_versions.yml")}
            self.assertEqual(len(versions_files), 1)
            versions = versions_files.pop().read_text()
            for entry in ('SPADES":\n    spades: 4.3.0\n', 'BUSCO_BUSCO":\n    busco: 6.1.0\n', 'MINIMAP2_INDEX":', 'MINIMAP2_ALIGN":', 'SAMTOOLS_STATS":'):
                self.assertIn(entry, versions)
