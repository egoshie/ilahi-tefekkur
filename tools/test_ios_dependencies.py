"""Do not let a transient CDN failure turn into a Git clone or hide a build error."""
import io
import os
import subprocess
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

import ios_dependencies as ios


class DependencyTests(unittest.TestCase):
    def test_run_is_scoped_and_trunk_is_cdn(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / 'env'
            calls = []

            def execute(command, env):
                calls.append(command)
                if command[0] == 'pod':
                    trunk = Path(env['CP_REPOS_DIR']) / 'trunk'
                    self.assertEqual(trunk.parent.parent.parent, Path(directory))
                    trunk.mkdir(parents=True)
                    (trunk / '.url').write_text(ios.CDN)

            with patch.dict(os.environ, RUNNER_TEMP=directory, GITHUB_ENV=str(output)), \
                    patch.object(ios.subprocess, 'run'), patch.object(ios, 'run_dependency', execute), \
                    patch.object(Path, 'is_dir', return_value=True), redirect_stdout(io.StringIO()):
                ios.configure(['--dart-define=CONFIG=release'])
            self.assertEqual(calls[0], ['pod', 'repo', 'add-cdn', 'trunk', 'https://cdn.cocoapods.org/'])
            self.assertIn('--no-codesign', calls[1])
            self.assertIn('--dart-define=CONFIG=release', calls[1])
            self.assertIn('CP_REPOS_DIR=', output.read_text())

    @patch('ios_dependencies.time.sleep')
    @patch('ios_dependencies.subprocess.run')
    def test_only_retry_network_errors(self, run, sleep):
        def result(code, out):
            return subprocess.CompletedProcess(['pod'], code, stdout=out)
        cdn = result(1, "fatal: repository 'https://cdn.cocoapods.org/' not found")
        outage = result(1, 'HTTP/2 503')
        run.side_effect = [cdn, outage, result(0, 'OK')]
        with redirect_stdout(io.StringIO()):
            ios.run_dependency(['pod'], os.environ)
            self.assertEqual([call.args[0] for call in sleep.call_args_list], [5, 10])
            run.reset_mock()
            run.side_effect = [outage] * 4
            with self.assertRaises(SystemExit) as error:
                ios.run_dependency(['pod'], os.environ)
            self.assertEqual(run.call_count, 3)
            self.assertEqual(error.exception.code, 1)
            run.reset_mock()
            run.side_effect = [result(65, 'Incompatible deployment target')]
            with self.assertRaises(SystemExit) as error:
                ios.run_dependency(['pod'], os.environ)
            self.assertEqual(run.call_count, 1)
            self.assertEqual(error.exception.code, 65)
