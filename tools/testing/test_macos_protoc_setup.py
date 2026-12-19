import os
from pathlib import Path
import re
import subprocess
import tempfile
import textwrap
import unittest


WORKFLOW = Path(__file__).resolve().parents[2] / '.github/workflows/upload-app-store-connect.yml'


class MacosProtocSetupTest(unittest.TestCase):
    def compiler_step(self):
        source = WORKFLOW.read_text()
        match = re.search(
            r'      - name: Install pinned protobuf compiler\n(.*?)(?=      - name:)',
            source, re.S,
        )
        self.assertIsNotNone(match, 'macOS must provision protoc before native hooks')
        return source, textwrap.dedent(match.group(1).split('run: |\n', 1)[1])

    def test_pinned_compiler_is_verified_before_extraction_and_hooks(self):
        source, step = self.compiler_step()
        self.assertLess(source.index('Install pinned protobuf compiler'), source.index('Install Flutter and generate sources'))
        for digest in (
            '47eb86a5ea0eed207916b81534774ab046036a66c2678cc3c2310c41cda9c2ed',
            '54960dc0dd71d714d653ec2050bd3f3b0e8393f4c3f174dffc89445e5cee601f',
        ):
            self.assertIn(digest, step)
        self.assertIn('/v37.1/protoc-37.1-osx-${protoc_arch}.zip', step)
        self.assertLess(step.index('shasum -a 256 -c -'), step.index('unzip -q'))
        self.assertLess(step.index("= 'libprotoc 37.1'"), step.index('>> "$GITHUB_ENV"'))
        self.assertIn('include/google/protobuf/descriptor.proto', step)
        self.assertEqual(subprocess.run(['bash', '-n'], input=step, text=True, capture_output=True).returncode, 0)

    def test_unknown_host_fails_before_any_download(self):
        _, step = self.compiler_step()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name, body in (
                ('uname', '#!/bin/sh\nprintf "unsupported\\n"\n'),
                ('curl', '#!/bin/sh\ntouch "$RUNNER_TEMP/download-attempted"\nexit 99\n'),
            ):
                file = root / name
                file.write_text(body)
                file.chmod(0o700)
            result = subprocess.run(
                ['bash', '-c', step], text=True, capture_output=True,
                env={**os.environ, 'PATH': f'{root}:{os.environ["PATH"]}', 'RUNNER_TEMP': directory},
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('Unsupported protoc host architecture', result.stderr)
            self.assertFalse((root / 'download-attempted').exists())
