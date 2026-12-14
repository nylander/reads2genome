import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which("nextflow"), "Nextflow is required")
class MappingWorkflowTest(unittest.TestCase):
    def test_multiple_samples_stats_and_versions(self):
        with tempfile.TemporaryDirectory() as directory:
            workdir = Path(directory)
            for sample in ("sample1", "sample2"):
                (workdir / f"{sample}.fasta").write_text(">contig\nACGT\n")
                (workdir / f"{sample}.fastq").write_text("@read\nACGT\n+\n!!!!\n")

            minimap2 = workdir / "minimap2"
            minimap2.write_text(
                "#!/bin/bash\n"
                "set -eu\n"
                "if [ \"${1:-}\" = --version ]; then echo 2.30; exit; fi\n"
                "while [ \"$#\" -gt 0 ]; do\n"
                "  if [ \"$1\" = -d ]; then touch \"$2\"; exit; fi\n"
                "  shift\n"
                "done\n"
                "echo alignment\n"
            )
            minimap2.chmod(0o755)
            samtools = workdir / "samtools"
            samtools.write_text(
                "#!/bin/bash\n"
                "set -eu\n"
                "command=$1; shift\n"
                "case \"$command\" in\n"
                "  version) echo 'samtools 1.25' ;;\n"
                "  sort)\n"
                "    while [ \"$#\" -gt 0 ]; do\n"
                "      if [ \"$1\" = -o ]; then\n"
                "        output=$2; bam=${output%%##idx##*}; index=${output#*##idx##}\n"
                "        cat >/dev/null; touch \"$bam\" \"$index\"; exit\n"
                "      fi\n"
                "      shift\n"
                "    done\n"
                "    exit 1 ;;\n"
                "  stats)\n"
                "    reference=; bam=\n"
                "    while [ \"$#\" -gt 0 ]; do\n"
                "      case \"$1\" in\n"
                "        --reference) reference=$2; shift 2 ;;\n"
                "        --threads) shift 2 ;;\n"
                "        *) bam=$1; shift ;;\n"
                "      esac\n"
                "    done\n"
                "    test -f \"$bam\" && test -f \"$bam.bai\" && test -f \"$reference\"\n"
                "    test \"$reference\" = \"${bam%.bam}.fasta\"\n"
                "    echo \"${bam%.bam}\" ;;\n"
                "  *) exit 1 ;;\n"
                "esac\n"
            )
            samtools.chmod(0o755)

            result = subprocess.run(
                [
                    "nextflow", "run", str(ROOT / "tests/mapping_workflow.nf"),
                    "--test_dir", str(workdir), "-work-dir", str(workdir / "work"),
                ],
                cwd=workdir,
                env={**os.environ, "PATH": f"{workdir}{os.pathsep}{os.environ['PATH']}", "NXF_ANSI_LOG": "false"},
                text=True,
                capture_output=True,
                timeout=180,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("MAPPING_STATS_OK", result.stdout)
            self.assertIn("MAPPING_VERSIONS_OK", result.stdout)
