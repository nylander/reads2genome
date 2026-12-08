import json
from pathlib import Path
import unittest


class NextflowSchemaTest(unittest.TestCase):
    def test_all_of_references_resolve(self):
        schema_path = Path(__file__).resolve().parents[1] / "nextflow_schema.json"
        schema = json.loads(schema_path.read_text())

        for group in schema["allOf"]:
            reference = group["$ref"]
            with self.subTest(reference=reference):
                target = schema
                self.assertTrue(reference.startswith("#/"))
                for token in reference[2:].split("/"):
                    key = token.replace("~1", "/").replace("~0", "~")
                    self.assertIn(key, target)
                    target = target[key]
