"""Offline contract checks. No desktop calls, network requests or release launch."""
import contextlib
import hashlib
import io
import json
from pathlib import Path
import sys
import tempfile
import time
from types import SimpleNamespace
from typing import Any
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
        self.artifact: dict[str, Any] = dict(id=int(h.ARTIFACT), name='windows-x64', expired=False,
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
            h.exercise(qa, lambda *args, **kwargs: win, proc, self.root / 'unused', profile, evidence)
            evidence.result['packageRechecked'] = rechecked
            evidence.result['displayPreparation'] = dict(restored=True)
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

    def orchestrate(self, *, prepare_error=None, exercise_error=None, restore_error=None):
        package = dict(executableSha256='1' * 64, buildInfoSha256='2' * 64, buildIdentity={})
        h.write_json(self.root / 'verified.json',
                     dict(candidate=h.CANDIDATE, workflow=WORKFLOW, archiveSha256=h.ARCHIVE_SHA))
        evidence = h.Evidence(self.root / 'evidence', WORKFLOW)
        self.addCleanup(evidence.log.close)
        display = Mock()
        display.prepare.return_value = dict(restored=False, changed=True)
        display.restore.return_value = dict(restored=True, changed=True)
        display.prepare.side_effect, display.restore.side_effect = prepare_error, restore_error
        with patch.object(h, 'os') as environment, patch.object(h.desktop_probe, 'require_interactive',
                return_value=dict(interactive=True)), patch.object(h, 'unpack'), \
                patch.dict(sys.modules, {'check_release': SimpleNamespace()}), \
                patch.object(h, 'package_info', return_value=package), patch.object(h, 'verify_zip'), \
                patch.object(h.desktop_probe, 'DisplayPreparation', return_value=display), \
                patch.object(h.subprocess, 'Popen') as launch, \
                patch.object(h, 'exercise', side_effect=exercise_error) as exercise, \
                contextlib.redirect_stdout(io.StringIO()):
            environment.name, environment.environ = 'nt', HOST
            environment.getenv.side_effect = HOST.get
            h.run(self.root, evidence)
        return evidence, display, launch, exercise

    def test_display_restored_in_finally_after_exercise(self):
        evidence, display, launch, exercise = self.orchestrate()
        display.prepare.assert_called_once_with()
        display.restore.assert_called_once_with()
        launch.assert_called_once()
        exercise.assert_called_once()
        self.assertEqual(evidence.result['displayPreparation'], dict(restored=True, changed=True))
        self.assertTrue(evidence.result['packageRechecked'])
        self.assertEqual(evidence.result['failures'], [])

    def test_prepare_failure_prevents_launch_and_still_restores(self):
        evidence, display, launch, exercise = self.orchestrate(
            prepare_error=h.desktop_probe.DesktopUnavailable('displayModeSetFailed'))
        launch.assert_not_called()
        exercise.assert_not_called()
        display.restore.assert_called_once_with()
        self.assertEqual(evidence.result['failures'], [dict(stage='displayPreparation', code='displayModeSetFailed')])

    def test_restore_failure_preserves_primary_error_and_never_passes(self):
        evidence, display, _, _ = self.orchestrate(
            exercise_error=h.Refused('firstProblem'),
            restore_error=h.desktop_probe.DesktopUnavailable('displayRestoreFailed'))
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(evidence.finish(), 1)
        self.assertEqual(evidence.result['failures'], [dict(stage='launch', code='firstProblem'),
                                                     dict(stage='displayRestore', code='displayRestoreFailed')])
        self.assertEqual(evidence.result['failure'], evidence.result['failures'][0])
        self.assertFalse(evidence.result['displayPreparation']['restored'])
        display.restore.assert_called_once_with()

    def test_successful_observation_cannot_pass_without_restoration(self):
        evidence = h.Evidence(self.root / 'evidence', WORKFLOW)
        self.addCleanup(evidence.log.close)
        evidence.result.update(observationComplete=True, runtimeIdentityVerified=True, normalCloseRequested=True,
                               exitValidated=True, packageRechecked=True,
                               displayPreparation=dict(restored=False), observedSeconds=1800, sampleCount=1800)
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(evidence.finish(), 1)
        self.assertFalse(evidence.result['passed'])
        self.assertEqual(evidence.result['qaProtocolVersion'], 2)

    def test_window_failure_survives_both_close_and_exit_read_failures(self):
        evidence = h.Evidence(self.root / 'evidence', WORKFLOW)
        self.addCleanup(evidence.log.close)
        evidence.result['package'] = dict(executableSha256='1' * 64, buildIdentity={})
        proc = Mock(pid=42)
        proc.poll.return_value = None
        qa = SimpleNamespace(windows=lambda p: [10], post=Mock(side_effect=RuntimeError('private details')),
                             library_file=lambda p: p / 'missing')
        with contextlib.redirect_stdout(io.StringIO()):
            h.exercise(qa, Mock(side_effect=h.Refused('firstWindowProblem')), proc, self.root / 'unused',
                       self.root, evidence)
            self.assertEqual(evidence.finish(), 1)
        self.assertEqual(evidence.result['failure'], dict(stage='window', code='firstWindowProblem'))
        self.assertEqual([row['stage'] for row in evidence.result['failures']], ['window', 'close', 'exitRead'])
        proc.terminate.assert_not_called()
        proc.kill.assert_not_called()

    def test_display_read_subversion_is_bound_in_both_hosted_and_result(self):
        evidence = h.Evidence(self.root / 'evidence', WORKFLOW)
        self.addCleanup(evidence.log.close)
        with contextlib.redirect_stdout(io.StringIO()):
            evidence.fail('displayPreparation', h.desktop_probe.DesktopUnavailable('displayModeHeaderUnsupported'))
            self.assertEqual(evidence.finish(), 1)
        rows = [json.loads(line) for line in (evidence.folder / 'observation.jsonl').read_text().splitlines()]
        result = json.loads((evidence.folder / 'result.json').read_text())
        self.assertEqual(rows[0]['displayReadVersion'], 1)
        self.assertEqual(result['displayReadVersion'], 1)
        self.assertEqual(rows[0]['qaProtocolVersion'], 2)
        self.assertEqual(result['qaProtocolVersion'], 2)

    def test_first_read_numeric_failure_survives_without_launch_or_observation(self):
        from test_desktop_probe import DisplaySystem

        fake = DisplaySystem()
        fake.current.size = 212
        display = fake.open()
        package = dict(executableSha256='1' * 64, buildInfoSha256='2' * 64, buildIdentity={})
        h.write_json(self.root / 'verified.json',
                     dict(candidate=h.CANDIDATE, workflow=WORKFLOW, archiveSha256=h.ARCHIVE_SHA))
        evidence = h.Evidence(self.root / 'evidence', WORKFLOW)
        self.addCleanup(evidence.log.close)
        display.record = evidence.record
        with patch.object(h, 'os') as environment, patch.object(h.desktop_probe, 'require_interactive',
                return_value=dict(interactive=True)), patch.object(h, 'unpack'), \
                patch.dict(sys.modules, {'check_release': SimpleNamespace()}), \
                patch.object(h, 'package_info', return_value=package), patch.object(h, 'verify_zip'), \
                patch.object(h.desktop_probe, 'DisplayPreparation', return_value=display), \
                patch.object(h.subprocess, 'Popen') as launch, patch.object(h, 'exercise') as exercise, \
                contextlib.redirect_stdout(io.StringIO()):
            environment.name, environment.environ = 'nt', HOST
            environment.getenv.side_effect = HOST.get
            h.run(self.root, evidence)
            self.assertEqual(evidence.finish(), 1)
        rows = [json.loads(line) for line in (evidence.folder / 'observation.jsonl').read_text().splitlines()]
        read, = [row for row in rows if row['kind'] == 'displayRead']
        self.assertEqual(read['returnedSize'], 212)
        self.assertEqual(read['reason'], 'unsupportedHeader')
        self.assertTrue(all(value is None for value in read['values'].values()))
        self.assertEqual(evidence.result['failure'],
                         dict(stage='displayPreparation', code='displayModeHeaderUnsupported'))
        self.assertEqual(evidence.result['observedSeconds'], 0)
        self.assertEqual(evidence.result['sampleCount'], 0)
        self.assertNotIn('pid', evidence.result)
        launch.assert_not_called()
        exercise.assert_not_called()
        fake.user.ChangeDisplaySettingsExW.assert_not_called()


    def progress_case(self, payload=None, *, locate_error=None, byte_error=None):
        path = self.root / 'checkpoint'
        if payload is not None:
            path.write_bytes(payload)
        events = []
        qa = SimpleNamespace(library_file=Mock(return_value=path, side_effect=locate_error))
        progress = h.Progress(qa, self.root, pid=42,
                              record=lambda kind, **fields: events.append(dict(kind=kind, **fields)))
        error = None
        value = None
        try:
            if byte_error is None:
                value = progress.read()
            else:
                with patch.object(Path, 'read_bytes', side_effect=byte_error):
                    value = progress.read()
        except Exception as caught:
            error = caught
        if error is not None:
            assert isinstance(error, h.ProgressReadError)
        return value, error, events, progress

    def test_diagnostic_subversion_binds_first_and_result(self):
        result, rows = self.simulate()
        self.assertEqual(rows[0]['diagnosticEvidenceVersion'], 1)
        self.assertEqual(result['diagnosticEvidenceVersion'], 1)
        self.assertIs(type(rows[0]['diagnosticEvidenceVersion']), int)
        self.assertIs(type(result['diagnosticEvidenceVersion']), int)
        checkpoint, = [row for row in rows if row['kind'] == 'checkpointRead']
        final, = [row for row in rows if row['kind'] == 'exit']
        self.assertLess(checkpoint['seq'], final['seq'])
        self.assertEqual(checkpoint['owner'], final['finalOwner'])
        self.assertEqual(checkpoint['persistedProgressSeconds'], final['finalPersistedProgressSeconds'])
        self.assertEqual(checkpoint['librarySha256'], final['finalLibrarySha256'])
        self.assertTrue(checkpoint['attempted'])
        self.assertEqual((checkpoint['phase'], checkpoint['outcome']), ('progress', 'accepted'))
        self.assertNotIn('progressRead', [row['kind'] for row in rows])

    def test_profile_location_json_failure_has_its_own_stage(self):
        _, error, events, progress = self.progress_case(locate_error=json.JSONDecodeError('private', 'secret', 0))
        self.assertIsInstance(error, h.ProgressReadError)
        assert isinstance(error, h.ProgressReadError)
        self.assertEqual((error.phase, error.outcome), ('locate', 'invalidJson'))
        self.assertEqual(str(error), 'invalidProfileSelectionJson')
        self.assertEqual(events, [dict(kind='progressRead', pid=42, phase='locate', outcome='invalidJson')])
        self.assertNotIn('secret', json.dumps(events))
        self.assertEqual(progress.last_read, dict(attempted=True, phase='locate', outcome='invalidJson'))

    def test_missing_file_is_path_failure_without_creating_data(self):
        _, error, events, _ = self.progress_case()
        assert isinstance(error, h.ProgressReadError)
        self.assertEqual((error.phase, error.outcome), ('path', 'notFound'))
        self.assertEqual(str(error), 'libraryNotFound')
        self.assertFalse((self.root / 'checkpoint').exists())
        self.assertEqual(events[0]['outcome'], 'notFound')

    def test_permission_and_other_io_failures_remain_distinct(self):
        for failure, outcome in ((PermissionError('private-path'), 'permissionDenied'),
                                 (OSError('private-path'), 'ioFailed')):
            _, error, events, _ = self.progress_case(b'{}', byte_error=failure)
            assert isinstance(error, h.ProgressReadError)
            with self.subTest(outcome=outcome):
                self.assertEqual((error.phase, error.outcome), ('bytes', outcome))
                self.assertEqual(events[0]['outcome'], outcome)
                self.assertNotIn('private', json.dumps(events))

    def test_encoding_json_structure_and_version_failures_are_classified(self):
        cases = [(b'\xff', 'decode', 'invalidEncoding'), (b'{', 'decode', 'invalidJson'),
                 (b'[]', 'structure', 'invalidStructure'), (b'{}', 'structure', 'invalidStructure'),
                 (b'{"version":1}', 'version', 'invalidVersion'),
                 (b'{"version":2.0}', 'version', 'invalidVersion'),
                 (b'{"version":2,"progress":[]}', 'structure', 'invalidStructure')]
        for payload, phase, outcome in cases:
            _, error, events, _ = self.progress_case(payload)
            assert isinstance(error, h.ProgressReadError)
            with self.subTest(phase=phase, outcome=outcome):
                self.assertEqual((error.phase, error.outcome), (phase, outcome))
                self.assertEqual(events, [dict(kind='progressRead', pid=42, phase=phase, outcome=outcome)])

    def test_missing_and_mistyped_owner_progress_are_rejected(self):
        for owner, seconds, missing in ((1, 2, True), (True, 2, False), (1, '2', False), (None, 2, False)):
            saved: dict[str, Any] = dict(version=2, progressSessionOwners={'lantern-1': owner}, progress={'lantern-1': seconds})
            if missing:
                saved['progress'].clear()
            _, error, events, _ = self.progress_case(json.dumps(saved).encode())
            assert isinstance(error, h.ProgressReadError)
            with self.subTest(owner=owner, seconds=seconds, missing=missing):
                self.assertEqual(error.phase, 'progress')
                self.assertEqual(error.outcome, 'progressMissing' if missing else 'progressTypeInvalid')
                self.assertEqual(str(error), 'missingSavedProgress')
                self.assertEqual(events[0]['outcome'], error.outcome)

    def test_successful_read_does_not_emit_per_sample_evidence(self):
        raw = json.dumps(dict(version=2, progressSessionOwners={'lantern-1': 9}, progress={'lantern-1': 11})).encode()
        value, error, events, progress = self.progress_case(raw)
        self.assertIsNone(error)
        self.assertEqual(value, (9, 11))
        self.assertEqual(events, [])
        self.assertEqual(progress.read(), (9, 11))
        self.assertEqual(events, [])
        self.assertEqual(progress.sha256, hashlib.sha256(raw).hexdigest())

    def cleanup_case(self, *, close_error=None, exit_code=0, read_payload=None, write_failure=False):
        path = self.root / 'checkpoint'
        if read_payload is not None:
            path.write_bytes(read_payload)
        proc = Mock(pid=42)
        proc.poll.return_value = None
        def wait(timeout):
            proc.poll.return_value = exit_code
        proc.wait.side_effect = wait
        win = Mock()
        win.verify_diagnostic.side_effect = h.Refused('diagnosticCopyUnavailable')
        win.close.side_effect = close_error
        qa = SimpleNamespace(library_file=lambda _: path)
        evidence = h.Evidence(self.root / 'cleanup-evidence', WORKFLOW)
        self.addCleanup(evidence.log.close)
        evidence.result['package'] = dict(executableSha256='1' * 64, buildIdentity={})
        original = evidence.record
        if write_failure:
            def record(kind, **fields):
                if kind in ('progressRead', 'checkpointRead'):
                    raise OSError('private-record')
                return original(kind, **fields)
            evidence.record = record
        with contextlib.redirect_stdout(io.StringIO()):
            h.exercise(qa, lambda *args, **kwargs: win, proc, self.root / 'unused', self.root, evidence)
            status = evidence.finish()
        rows = [json.loads(line) for line in (evidence.folder / 'observation.jsonl').read_text().splitlines()]
        self.assertEqual(status, 1)
        self.assertEqual(evidence.result['failure'], dict(stage='diagnostic', code='diagnosticCopyUnavailable'))
        self.assertEqual((evidence.result['observedSeconds'], evidence.result['sampleCount']), (0, 0))
        self.assertNotIn('initialInput', [row['kind'] for row in rows])
        self.assertNotIn('begin', [row['kind'] for row in rows])
        proc.terminate.assert_not_called()
        proc.kill.assert_not_called()
        win.close.assert_called_once()
        self.assertNotIn('private', json.dumps(rows) + json.dumps(evidence.result))
        return evidence.result, rows, proc

    def test_diagnostic_primary_survives_normal_exit_with_missing_library(self):
        result, rows, proc = self.cleanup_case()
        self.assertEqual([f['code'] for f in result['failures']], ['diagnosticCopyUnavailable', 'libraryNotFound'])
        checkpoint, = [row for row in rows if row['kind'] == 'checkpointRead']
        self.assertTrue(checkpoint['attempted'])
        self.assertEqual((checkpoint['phase'], checkpoint['outcome']), ('path', 'notFound'))
        self.assertIsNone(checkpoint['owner'])
        self.assertIsNone(checkpoint['librarySha256'])
        self.assertEqual(rows[-2]['kind'], 'exit')
        self.assertEqual(result['exitCode'], 0)
        proc.wait.assert_called_once_with(timeout=15)

    def test_not_exited_checkpoint_is_explicit_and_does_not_read(self):
        result, rows, proc = self.cleanup_case(close_error=RuntimeError('private-close'))
        checkpoint, = [row for row in rows if row['kind'] == 'checkpointRead']
        self.assertIs(checkpoint['attempted'], False)
        self.assertEqual((checkpoint['phase'], checkpoint['outcome']), ('notAttempted', 'notExited'))
        self.assertEqual([f['stage'] for f in result['failures']], ['diagnostic', 'close', 'exitRead'])
        self.assertNotIn('progressRead', [row['kind'] for row in rows])
        proc.wait.assert_not_called()

    def test_cleanup_record_failure_keeps_primary_and_exit_attempt(self):
        result, rows, _ = self.cleanup_case(write_failure=True)
        self.assertEqual(result['failures'][0]['code'], 'diagnosticCopyUnavailable')
        self.assertIn(dict(stage='exitRead', code='libraryNotFound'), result['failures'])
        self.assertIn(dict(stage='checkpointEvidence', code='checkpointRecordFailed'), result['failures'])
        self.assertIn('exit', [row['kind'] for row in rows])

    def test_progress_recorder_failure_preserves_read_error(self):
        progress = h.Progress(SimpleNamespace(library_file=lambda _: self.root / 'missing'), self.root,
                              pid=42, record=Mock(side_effect=OSError('private-write')))
        with self.assertRaisesRegex(h.ProgressReadError, '^libraryNotFound$'):
            progress.read()
        self.assertEqual(progress.last_read['outcome'], 'notFound')

    def test_evidence_write_failure_cannot_replace_earlier_read_failure(self):
        evidence = h.Evidence(self.root / 'write-evidence', WORKFLOW)
        self.addCleanup(evidence.log.close)
        original = evidence.log
        evidence.log = Mock(wraps=original)
        evidence.log.write.side_effect = OSError('private-write')
        progress = h.Progress(SimpleNamespace(library_file=lambda _: self.root / 'missing'), self.root,
                              pid=42, record=evidence.record)
        with self.assertRaises(h.ProgressReadError) as caught:
            progress.read()
        evidence.fail('exitRead', caught.exception)
        self.assertEqual(evidence.result['failures'][0], dict(stage='exitRead', code='libraryNotFound'))
        self.assertIn(dict(stage='evidence', code='recordWriteFailed'), evidence.result['failures'])
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(evidence.finish(), 1)
        self.assertEqual(evidence.result['failure'], dict(stage='exitRead', code='libraryNotFound'))
        self.assertFalse(evidence.result['passed'])
        original.close()

    def test_process_poll_failure_still_retains_checkpoint_and_exit_attempt(self):
        evidence = h.Evidence(self.root / 'poll-evidence', WORKFLOW)
        self.addCleanup(evidence.log.close)
        proc = Mock(pid=42)
        proc.poll.side_effect = OSError('private-poll')
        progress = Mock()
        with contextlib.redirect_stdout(io.StringIO()):
            h.close_and_read(Mock(), proc, Mock(), progress, evidence)
        evidence.log.flush()
        rows = [json.loads(line) for line in (evidence.folder / 'observation.jsonl').read_text().splitlines()]
        self.assertEqual([row['kind'] for row in rows][-2:], ['checkpointRead', 'exit'])
        checkpoint = rows[-2]
        self.assertFalse(checkpoint['attempted'])
        self.assertEqual(checkpoint['outcome'], 'notExited')
        progress.read.assert_not_called()

    def test_launch_record_failure_still_closes_child_without_initial_input(self):
        evidence = h.Evidence(self.root / 'launch-write-evidence', WORKFLOW)
        self.addCleanup(evidence.log.close)
        evidence.result['package'] = dict(executableSha256='1' * 64, buildIdentity={})
        original = evidence.record
        def record(kind, **fields):
            if kind == 'launched':
                raise OSError('private-write')
            original(kind, **fields)
        evidence.record = record
        proc = Mock(pid=42)
        proc.poll.return_value = None
        def wait(timeout):
            proc.poll.return_value = 0
        proc.wait.side_effect = wait
        qa = SimpleNamespace(windows=Mock(return_value=[10]), post=Mock(),
                             library_file=lambda _: self.root / 'missing')
        make_window = Mock()
        with contextlib.redirect_stdout(io.StringIO()):
            h.exercise(qa, make_window, proc, self.root / 'unused', self.root, evidence)
        make_window.assert_not_called()
        qa.post.assert_called_once_with(10, proc, 0x10)
        self.assertEqual(evidence.result['failures'][0], dict(stage='launchEvidence', code='operationFailed'))
        self.assertEqual(evidence.result['sampleCount'], 0)
        self.assertTrue(evidence.result['normalCloseRequested'])


if __name__ == '__main__':
    unittest.main()
