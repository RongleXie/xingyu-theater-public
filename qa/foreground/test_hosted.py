"""Offline contract checks. No desktop calls, network requests or release launch."""
import contextlib
import hashlib
import io
import json
from pathlib import Path
import tempfile
import time
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch
from zipfile import ZipFile

import hosted as h


WORKFLOW = dict(commit='a' * 40, run='12345', runAttempt='1')
HOST = dict(GITHUB_ACTIONS='true', GITHUB_EVENT_NAME='push', GITHUB_REPOSITORY=h.REPO,
            GITHUB_REPOSITORY_ID=str(h.REPO_ID), GITHUB_RUN_ID='12345', GITHUB_RUN_ATTEMPT='1',
            GITHUB_SHA=WORKFLOW['commit'], GITHUB_REF='refs/heads/qa/v6-foreground-12-31',
            FOREGROUND_RUNNER='github-hosted', RUNNER_OS='Windows', RUNNER_ARCH='X64')
REVIEW = dict(pid=42, width=1264, height=681, diagnosticReviewed=True,
              returnedToLocalHome=True, foregroundAfterReview=True, diagnosticSha256='b' * 64)


class HostedTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.run_info = dict(id=int(h.RUN), run_attempt=int(h.ATTEMPT), head_sha=h.COMMIT,
                             status='completed', conclusion='success',
                             repository={'full_name': h.REPO}, head_repository={'full_name': h.REPO})
        self.artifact = dict(id=int(h.ARTIFACT), name='windows-x64', expired=False,
                             size_in_bytes=h.ARCHIVE_SIZE, digest='sha256:' + h.ARCHIVE_SHA,
                             workflow_run=dict(id=int(h.RUN), head_sha=h.COMMIT,
                                               head_branch='feat/v6-public-12-30',
                                               repository_id=h.REPO_ID, head_repository_id=h.REPO_ID))

    def test_hosted_binding_and_no_inherited_tokens(self):
        self.assertEqual(h.hosted_context(HOST), WORKFLOW)
        for key in HOST:
            with self.subTest(key=key), self.assertRaises(h.Refused):
                h.hosted_context(dict(HOST, **{key: 'wrong'}))
        with patch.dict(h.os.environ, dict(GH_TOKEN='secret-value', GITHUB_TOKEN='secret-value',
                                           ACTIONS_RUNTIME_TOKEN='secret-value')):
            env = h.child_environment(self.root)
        for key in ('APPDATA', 'LOCALAPPDATA', 'TEMP', 'TMP'):
            self.assertEqual(env[key], str(self.root))
        self.assertNotIn('secret-value', env.values())

    def test_runner_refuses_local_context_before_any_desktop_calls(self):
        with patch.dict(h.os.environ, {}, clear=True), patch.object(h.subprocess, 'Popen') as launch, \
                patch.object(h.desktop_probe, 'require_interactive') as probe:
            with self.assertRaises(h.Refused):
                h.main('run')
            launch.assert_not_called()
            probe.assert_not_called()

    def test_metadata_mismatches(self):
        h.check_metadata(self.run_info, self.artifact)
        for changes in [dict(run_attempt=2), dict(run_attempt=True), dict(conclusion='failure'),
                        dict(head_sha='f' * 40), dict(head_repository={'full_name': 'other'})]:
            with self.assertRaises(h.Refused):
                h.check_metadata(dict(self.run_info, **changes), self.artifact)
        for changes in [dict(expired=True), dict(id=1), dict(digest='changed'),
                        dict(workflow_run=dict(self.artifact['workflow_run'], head_repository_id=1))]:
            with self.assertRaises(h.Refused):
                h.check_metadata(self.run_info, dict(self.artifact, **changes))

    def test_binary_transfer_preserves_bytes_and_fails_on_change(self):
        binary = bytes(range(256))
        requests = []

        def api(args, **kwargs):
            endpoint = args[-1]
            requests.append((endpoint, kwargs['timeout']))
            if endpoint.endswith('/zip'):
                kwargs['stdout'].write(binary)
                return SimpleNamespace(stdout=None)
            value = self.run_info if '/attempts/' in endpoint else self.artifact
            return SimpleNamespace(stdout=json.dumps(value).encode())

        sha = hashlib.sha256(binary).hexdigest()
        self.artifact.update(size_in_bytes=len(binary), digest='sha256:' + sha)
        with patch.object(h.subprocess, 'run', side_effect=api), \
                patch.object(h, 'ARCHIVE_SIZE', len(binary)), patch.object(h, 'ARCHIVE_SHA', sha):
            h.download(self.root, WORKFLOW)
            base = f'repos/{h.REPO}/actions/'
            self.assertEqual(requests, [
                (base + f'runs/{h.RUN}/attempts/{h.ATTEMPT}', 30),
                (base + f'artifacts/{h.ARTIFACT}', 30),
                (base + f'artifacts/{h.ARTIFACT}/zip', 600),
            ])
            archive = self.root / 'candidate.zip'
            self.assertEqual(archive.read_bytes(), binary)
            archive.write_bytes(binary[::-1])
            with self.assertRaises(h.Refused):
                h.verify_zip(archive)

    def test_exact_archive_inventory(self):
        payload = json.dumps({'sha256': {h.EXE: 'synthetic'}}).encode()
        for extra in (False, True):
            archive = self.root / f'{extra}.zip'
            target = self.root / str(extra)
            with ZipFile(archive, 'x') as z:
                z.writestr(h.MANIFEST, payload)
                z.writestr(h.EXE, b'synthetic')
                if extra:
                    z.writestr('extra.txt', b'surplus')
            with patch.object(h, 'MANIFEST_SHA', hashlib.sha256(payload).hexdigest()), \
                    patch.object(h, 'ARCHIVE_SIZE', archive.stat().st_size), \
                    patch.object(h, 'ARCHIVE_SHA', h.digest(archive)):
                if extra:
                    with self.assertRaises(h.Refused):
                        h.unpack(archive, target)
                    self.assertFalse(target.exists())
                else:
                    h.unpack(archive, target)
                    self.assertEqual((target / h.EXE).read_bytes(), b'synthetic')

    def test_diagnostic_fields_are_closed_and_bound(self):
        self.assertEqual(h.confirm_diagnostic(REVIEW, 42), REVIEW)
        for changes in [dict(pid=23), dict(diagnosticSha256='bad'), dict(returnedToLocalHome=False),
                        dict(clipboard='untrusted'), dict(diagnosticReviewed=1)]:
            with self.assertRaises(h.Refused):
                h.confirm_diagnostic(dict(REVIEW, **changes), 42)

    def test_library_path_must_be_stable_and_inside_profile(self):
        profile = self.root / 'profile'
        profile.mkdir()
        first, second = profile / 'first', profile / 'second'
        outside = self.root / 'other'
        for path in (first, second, outside):
            h.write_json(path, dict(version=2, progressSessionOwners={'lantern-1': 1},
                                    progress={'lantern-1': 10}))
        qa = SimpleNamespace(library_file=Mock(side_effect=[first, second, outside]))
        progress = h.Progress(qa, profile)
        self.assertEqual(progress.read(), (1, 10))
        with self.assertRaises(h.Refused):
            progress.read()
        with self.assertRaises(h.Refused):
            h.Progress(qa, profile).read()

    def simulate(self, *, identity=True, interrupt=False, lose_at=0, final_owner=1,
                 exit_code=0, rechecked=True):
        profile = self.root / 'profile'
        profile.mkdir()
        proc = Mock(pid=42)
        proc.poll.return_value = None
        def wait(timeout):
            proc.poll.return_value = exit_code
            h.write_json(profile / 'data', dict(version=2, progressSessionOwners={'lantern-1': final_owner},
                                                progress={'lantern-1': 14}))
        proc.wait.side_effect = wait
        qa = SimpleNamespace(library_file=lambda p: p / 'data', post=Mock(), time=time)
        original_post = qa.post
        win = Mock(view=11)
        win.verify_diagnostic.return_value = dict(REVIEW, diagnosticReviewed=identity)
        def check(process, _profile):
            for key in (0x100, 0x101) * 2:
                qa.time.sleep(0)
                qa.post(11, process, key, 13, 0)
                if interrupt:
                    win.require_foreground.side_effect = RuntimeError('secret-value')
            return 1, 5
        qa.check = check
        original_observe = h.observation.observe
        def simulate_clock(pid, owner, checkpoint, read, foreground, metrics, rewind, record):
            t = 0
            def advance(seconds):
                nonlocal t
                t += seconds
                if t == lose_at:
                    win.require_foreground.side_effect = RuntimeError('secret-value')
            return original_observe(pid, owner, checkpoint, lambda: (1, 5 + (t - 1) % 10 + 1 if t else 5),
                                    foreground, lambda: dict.fromkeys(h.observation.METRICS, 100),
                                    rewind, record, clock=lambda: t, sleep=advance)

        # The fixture reaches 15 s before its requested rewind, then returns to 6 s.
        folder = self.root / 'evidence'
        evidence = h.Evidence(folder, WORKFLOW)
        self.addCleanup(evidence.log.close)
        evidence.result['package'] = dict(executableSha256='1' * 64, buildInfoSha256='2' * 64,
                                          buildIdentity={})
        with patch.object(h.observation, 'observe', side_effect=simulate_clock), \
                contextlib.redirect_stdout(io.StringIO()):
            h.exercise(qa, lambda *args: win, proc, self.root / 'unused', profile, evidence)
            evidence.result['packageRechecked'] = rechecked
            status = evidence.finish()
        self.assertIs(qa.time, time)
        self.assertIs(qa.post, original_post)
        win.close.assert_called_once()
        proc.terminate.assert_not_called()
        proc.kill.assert_not_called()
        summary = (folder / 'result.json').read_text(encoding='utf-8')
        result = json.loads(summary)
        path = folder / 'observation.jsonl'
        text = path.read_text(encoding='utf-8')
        self.assertNotIn('secret-value', text + summary)
        self.assertEqual(result['observationSha256'], h.digest(path))
        self.assertEqual(status == 0, result['passed'])
        rows = [json.loads(line) for line in text.splitlines()]
        self.assertEqual([r['seq'] for r in rows], list(range(1, len(rows) + 1)))
        return result, rows

    def test_verified_identity_and_complete_simulated_interval(self):
        result, rows = self.simulate()
        self.assertTrue(result['passed'])
        self.assertEqual(result['sampleCount'], 1800)
        self.assertEqual(result['finalPersistedProgressSeconds'], 14)
        begin, = [row for row in rows if row['kind'] == 'begin']
        self.assertEqual(begin['candidate'], h.CANDIDATE)
        self.assertTrue(begin['runtimeIdentityVerified'])
        self.assertEqual(begin['buildInfoSha256'], '2' * 64)

    def test_interrupted_initial_input_never_begins_observation(self):
        result, rows = self.simulate(interrupt=True)
        self.assertFalse(result['passed'])
        self.assertEqual(result['failure']['stage'], 'initialPlayback')
        self.assertNotIn('begin', [r['kind'] for r in rows])

    def test_failure_keeps_partial_observation(self):
        result, _ = self.simulate(lose_at=5)
        self.assertFalse(result['passed'])
        self.assertEqual(result['sampleCount'], 5)
        self.assertEqual(result['failure']['code'], 'foregroundObservationInterrupted')

    def test_rejected_diagnostic_never_sends_enter(self):
        result, rows = self.simulate(identity=False)
        self.assertFalse(result['passed'])
        self.assertNotIn('initialInput', [r['kind'] for r in rows])

    def test_wrong_final_owner_rejected(self):
        result, _ = self.simulate(final_owner=2)
        self.assertFalse(result['passed'])
        self.assertEqual(result['failure']['code'], 'finalProgressOwnerChanged')

    def test_nonzero_exit_rejected(self):
        result, _ = self.simulate(exit_code=1)
        self.assertFalse(result['passed'])
        self.assertEqual(result['failure']['code'], 'playerDidNotExitNormally')

    def test_missing_package_recheck_rejected(self):
        result, _ = self.simulate(rechecked=False)
        self.assertFalse(result['passed'])


if __name__ == '__main__':
    unittest.main()
