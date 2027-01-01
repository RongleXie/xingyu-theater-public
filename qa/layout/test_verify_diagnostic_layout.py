"""Offline regressions for the layout selector, input binding and executor."""
from __future__ import annotations

from copy import deepcopy
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from typing import Any
from unittest.mock import Mock, patch

import verify_diagnostic_layout as layout

ROOT = Path(__file__).resolve().parents[2]
SHA = 'a' * 40
ENV = dict(GITHUB_ACTIONS='true', RUNNER_OS='Windows', RUNNER_ARCH='X64',
    FOREGROUND_RUNNER='github-hosted', GITHUB_EVENT_NAME='push',
    GITHUB_REPOSITORY=layout.REPOSITORY, GITHUB_REPOSITORY_ID=str(layout.REPOSITORY_ID),
    GITHUB_REF=layout.REF, GITHUB_SHA=SHA, GITHUB_RUN_ID='12345', GITHUB_RUN_ATTEMPT='1',
    GITHUB_WORKFLOW_REF=layout.REPOSITORY + '/.github/workflows/foreground.yml@' + layout.REF)


def payload(message: str) -> dict:
    return dict(repository=dict(full_name=layout.REPOSITORY, id=layout.REPOSITORY_ID),
        ref=layout.REF, deleted=False, after=SHA,
        head_commit=dict(id=SHA, message=message), commits=[dict(id=SHA, message=message)])


def case(name: str = 'primaryShort') -> dict:
    stages = layout.PRIMARY_STAGES if name == 'primaryShort' else layout.KEYBOARD_STAGES
    if name == 'noticeRemoved':
        stages = ('home', 'noticeRemoved', *layout.KEYBOARD_STAGES[1:])
    rows: list[dict[str, Any]] = [dict(stage=stage, rect=None, point=None, containsPoint=False, hit=False,
        scrollOffset=0, dialog=stage in ('dialogOpened', 'textFocused', 'selected', 'copied'),
        settings=stage not in ('home', 'noticeRemoved', 'settingsTarget', 'homeRestored'),
        targetFocus=stage in ('textFocused', 'selected', 'copied', 'dialogClosed'),
        textFocus=stage in ('textFocused', 'selected', 'copied'),
        selectionBase=0, selectionExtent=42 if stage in ('selected', 'copied') else 0,
        textLength=42) for stage in stages]
    points = dict(settingsTarget=[1183, 60], trackTarget=[1259, 625],
                  diagnosticTarget=[124, 501], textTarget=[380, 235],
                  barrierTarget=[20, 515], returnTarget=[128, 631])
    for row in rows:
        if row['stage'] in points:
            row.update(point=points[row['stage']], rect=[0, 0, 1264, 681],
                       containsPoint=True, hit=True)
        if row['stage'] == 'barrierTarget':
            row.update(rect=[300, 100, 800, 450], containsPoint=False, hit=False)
        if row['stage'] == 'trackScrolled':
            row['scrollOffset'] = 300
    width, height = dict(smallReachability=(750, 404), largeReachability=(1280, 720)).get(name, (1264, 681))
    return dict(case=name, width=width, height=height,
        textScale=1.12 if name == 'textScale112' else 1, fontLengths=[2001, 2002, 2003],
        copyCalls=1, networkAttempts=0, completed=True, cleaned=True, rows=rows)


def report(values: list[dict] | None = None, *, success: bool = True) -> bytes:
    events: list[dict] = []
    for identifier, value in enumerate(values if values is not None else [case(n) for n in layout.CASES], 1):
        events.extend([
            dict(type='testStart', test=dict(id=identifier, name='qa diagnostic layout ' + value['case'])),
            dict(type='print', testID=identifier, message='DIAGNOSTIC_LAYOUT ' + json.dumps(value)),
            dict(type='testDone', testID=identifier, result='success' if success else 'failure', skipped=False)])
    events.append(dict(type='done', success=success))
    return b'\n'.join(json.dumps(event).encode() for event in events) + b'\n'


class SelectorTests(unittest.TestCase):
    def select(self, message: str, *, event: dict | None = None, env: dict | None = None,
               actual_message: str | None = None) -> dict:
        with patch.object(layout, 'repository_root'), patch.object(layout, 'git', return_value=(SHA + '\n').encode()), \
             patch.object(layout, 'commit_message', return_value=message if actual_message is None else actual_message):
            return layout.select_phase(ROOT, payload(message) if event is None else event, ENV if env is None else env)

    def test_ordinary_push_is_layout_only(self):
        value = self.select('test: prepare diagnostic layout')
        self.assertEqual(value['phase'], 'layout')
        self.assertEqual(value['requestedPhase'], 'layout')
        self.assertFalse(value['observationEnabled'])
        self.assertFalse(value['exactMessageMatched'])

    def test_exact_message_records_request_but_keeps_p1_closed(self):
        value = self.select(layout.OBSERVATION_MESSAGE)
        self.assertEqual(value['requestedPhase'], 'observation')
        self.assertTrue(value['exactMessageMatched'])
        self.assertEqual(value['phase'], 'layout')
        self.assertIs(value['observationEnabled'], False)

    def test_body_substring_whitespace_and_extra_lf_are_ordinary(self):
        for message in ['prefix ' + layout.OBSERVATION_MESSAGE, layout.OBSERVATION_MESSAGE + ' ',
                        ' ' + layout.OBSERVATION_MESSAGE, layout.OBSERVATION_MESSAGE + '\n',
                        layout.OBSERVATION_MESSAGE + '\n\nbody', 'body\n' + layout.OBSERVATION_MESSAGE]:
            with self.subTest(message=message):
                self.assertFalse(self.select(message)['exactMessageMatched'])

    def test_following_ordinary_push_returns_to_layout_request(self):
        self.select(layout.OBSERVATION_MESSAGE)
        self.assertEqual(self.select('test: later layout change')['requestedPhase'], 'layout')

    def test_each_host_and_workflow_binding_is_required(self):
        for key in ENV:
            with self.subTest(key=key), self.assertRaises(layout.Refused):
                self.select('layout', env=dict(ENV, **{key: 'wrong'}))

    def test_deleted_wrong_repository_ref_head_or_commit_list_refuses(self):
        events = [dict(payload('layout'), deleted=True), dict(payload('layout'), ref='refs/heads/main'),
            dict(payload('layout'), after='b' * 40), dict(payload('layout'), head_commit=None),
            dict(payload('layout'), repository=dict(full_name=layout.REPOSITORY, id=True)),
            dict(payload('layout'), commits=[]), dict(payload('layout'), commits=[dict(id=SHA, message='other')])]
        duplicate = payload('layout')
        duplicate['commits'] *= 2
        events.append(duplicate)
        for event in events:
            with self.subTest(event=event), self.assertRaises(layout.Refused):
                self.select('layout', event=event)

    def test_checkout_sha_and_complete_git_message_must_match_payload(self):
        with self.assertRaisesRegex(layout.Refused, 'commitMessageMismatch'):
            self.select(layout.OBSERVATION_MESSAGE, actual_message=layout.OBSERVATION_MESSAGE + '\n\nbody')
        with patch.object(layout, 'repository_root'), patch.object(layout, 'git', return_value=b'b' * 40 + b'\n'), \
             self.assertRaisesRegex(layout.Refused, 'checkoutHeadMismatch'):
            layout.select_phase(ROOT, payload('layout'), ENV)

    def test_git_message_removes_exactly_one_terminal_lf(self):
        for message, expected in [(b'layout\n', 'layout'), (b'layout\n\n', 'layout\n'),
                                  (b'layout \n', 'layout '), (b'layout\n\nbody\n', 'layout\n\nbody')]:
            with patch.object(layout, 'git', return_value=b'tree abc\n\n' + message):
                self.assertEqual(layout.commit_message(ROOT, SHA), expected)


class MeasurementTests(unittest.TestCase):
    def test_all_required_cases_validate_and_remain_separate(self):
        values = layout.parse_test_output(report())
        self.assertEqual([v['case'] for v in values], list(layout.CASES))
        self.assertEqual(values[0]['rows'][3]['point'], [1259, 625])
        self.assertTrue(all(r['point'] is None for value in values[1:] for r in value['rows']))

    def test_zero_missing_duplicate_and_reordered_cases_refuse(self):
        values = [case(n) for n in layout.CASES]
        for group in [[], values[:-1], values + [values[0]], list(reversed(values))]:
            with self.subTest(count=len(group)), self.assertRaises(layout.Refused):
                layout.parse_test_output(report(group))

    def test_failed_skipped_missing_done_and_error_refuse(self):
        events = [json.loads(line) for line in report().splitlines()]
        versions = []
        failed = deepcopy(events)
        failed[2]['result'] = 'failure'
        versions.append(failed)
        skipped = deepcopy(events)
        skipped[2]['skipped'] = True
        versions.append(skipped)
        versions.extend([events[:-1], [dict(type='error', error='private content'), *events]])
        for version in versions:
            with self.assertRaises(layout.Refused):
                layout.parse_test_output(b'\n'.join(json.dumps(e).encode() for e in version))

    def test_partial_failure_preserves_numeric_prefix_without_success(self):
        value = case()
        value.update(completed=False, copyCalls=0, rows=value['rows'][:3])
        data = report([value], success=False)
        self.assertEqual(layout.parse_test_output(data, complete=False), [value])
        with self.assertRaises(layout.Refused):
            layout.parse_test_output(data)

    def test_completed_report_requires_done_to_be_the_last_event(self):
        events = [json.loads(line) for line in report().splitlines()]
        for reordered in [[events[-1], *events[:-1]],
                          [*events, dict(type='debug', message='late')]]:
            with self.subTest(first=reordered[0]['type']), self.assertRaisesRegex(layout.Refused, 'eventAfterTestCompletion'):
                layout.parse_test_output(b'\n'.join(json.dumps(event).encode() for event in reordered))

    def test_case_measurement_requires_its_test_to_still_be_active(self):
        events = [json.loads(line) for line in report().splitlines()]
        events[1], events[2] = events[2], events[1]
        for complete in (True, False):
            with self.subTest(complete=complete), self.assertRaisesRegex(layout.Refused, 'caseTestMismatch'):
                layout.parse_test_output(b'\n'.join(json.dumps(event).encode() for event in events), complete=complete)

    def test_protocol_metadata_and_loading_test_remain_accepted(self):
        events = [dict(type='start', protocolVersion='0.1.1', runnerVersion='1.0'),
            dict(type='suite', suite=dict(id=0, platform='vm', path='fixture.dart')),
            dict(type='testStart', test=dict(id=0, name='loading fixture.dart', suiteID=0)),
            dict(type='allSuites', count=1),
            dict(type='testDone', testID=0, result='success', skipped=False, hidden=True)]
        data = b'\n'.join(json.dumps(event).encode() for event in events) + b'\n' + report()
        self.assertEqual(len(layout.parse_test_output(data)), len(layout.CASES))

    def test_failure_before_font_loading_can_be_sanitized(self):
        value = case()
        value.update(completed=False, copyCalls=0, fontLengths=[], rows=[])
        self.assertEqual(layout.validate_case(value, complete=False), value)
        with self.assertRaises(layout.Refused):
            layout.validate_case(value)

    def test_private_or_unknown_fields_are_rejected_even_on_failure(self):
        for field in ['text', 'clipboard', 'exception', 'path', 'identity']:
            value = dict(case(), **{field: 'private-content'})
            with self.subTest(field=field), self.assertRaises(layout.Refused):
                layout.parse_test_output(report([value], success=False), complete=False)
        value = case()
        value['rows'][0]['text'] = 'private-content'
        with self.assertRaises(layout.Refused):
            layout.validate_case(value, complete=False)

    def test_geometry_is_bounded_finite_numeric_and_excludes_bool(self):
        for item in [float('nan'), float('inf'), True, 'private-content', 100001]:
            value = case()
            value['rows'][0]['rect'] = [item, 0, 1, 1]
            with self.subTest(item=item), self.assertRaises(layout.Refused):
                layout.validate_case(value, complete=False)

    def test_semantic_failures_refuse(self):
        for key, replacement in [('copyCalls', 0), ('networkAttempts', 1), ('completed', False),
                                 ('cleaned', False), ('fontLengths', []), ('width', 1280),
                                 ('textScale', 1.12)]:
            with self.subTest(key=key), self.assertRaises(layout.Refused):
                layout.validate_case(dict(case(), **{key: replacement}))
        for stage, key, replacement in [('selected', 'selectionExtent', 41),
                ('textFocused', 'textFocus', False), ('dialogOpened', 'dialog', False),
                ('homeRestored', 'scrollOffset', 10), ('settingsTarget', 'hit', False),
                ('dialogClosed', 'targetFocus', False), ('homeRestored', 'settings', True),
                ('trackScrolled', 'scrollOffset', 0), ('barrierTarget', 'containsPoint', True)]:
            value = case()
            next(row for row in value['rows'] if row['stage'] == stage)[key] = replacement
            with self.subTest(stage=stage, key=key), self.assertRaises(layout.Refused):
                layout.validate_case(value)

    def test_original_points_and_sensitivity_point_absence_are_enforced(self):
        value = case()
        value['rows'][1]['point'] = [1182, 60]
        with self.assertRaises(layout.Refused):
            layout.validate_case(value)
        value = case('smallReachability')
        value['rows'][0]['point'] = [10, 10]
        with self.assertRaises(layout.Refused):
            layout.validate_case(value)

    def test_reordered_measurement_and_wrong_test_binding_refuse(self):
        value = case()
        value['rows'][0], value['rows'][1] = value['rows'][1], value['rows'][0]
        with self.assertRaises(layout.Refused):
            layout.validate_case(value, complete=False)
        events = [json.loads(line) for line in report().splitlines()]
        events[1]['testID'] = 999
        with self.assertRaises(layout.Refused):
            layout.parse_test_output(b'\n'.join(json.dumps(e).encode() for e in events))

    def test_duplicate_keys_and_nonfinite_json_refuse(self):
        for text in ['{"x":1,"x":2}', '{"x":NaN}', '{"x":Infinity}']:
            with self.assertRaises(layout.Refused):
                layout.strict_json(text)


class InventoryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        manifest = layout.read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        cls.originals = layout.blobs(ROOT, manifest['candidate']['commit'], list(manifest['inputs']))

    def ci_blob_bytes(self):
        # Model the CI LF checkout for generated-path tests without rewriting local app files.
        read = Path.read_bytes
        def bound(path: Path) -> bytes:
            try:
                relative = path.relative_to(ROOT).as_posix()
            except ValueError:
                return read(path)
            return self.originals[relative] if relative in self.originals else read(path)
        return patch.object(Path, 'read_bytes', bound)

    def test_real_candidate_blobs_and_checkout_are_compared_exactly(self):
        manifest = layout.read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        originals = layout.blobs(ROOT, manifest['candidate']['commit'], list(manifest['inputs']))
        if any((ROOT / path).read_bytes() != data for path, data in originals.items()):
            with self.assertRaisesRegex(layout.Refused, 'actualInputBytesMismatch'):
                layout.verify_inputs(ROOT, manifest, copied=False)
            return
        value = layout.verify_inputs(ROOT, manifest, copied=False)
        self.assertTrue(value['verified'])
        self.assertEqual(value['fileCount'], len(manifest['inputs']))

    def test_manifest_does_not_normalize_or_omit_render_local_test(self):
        manifest = layout.read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        self.assertIn('app/tool/render_local_test.dart', manifest['inputs'])
        self.assertEqual(manifest['checkoutPolicy'], 'exactGitBlobBytesLF')
        self.assertGreater(len(manifest['inputs']), 200)
        self.assertEqual(set(manifest['inputs']), set(layout.blobs(ROOT, manifest['candidate']['commit'], list(manifest['inputs']))))

    def test_empty_blob_inventory_refuses_before_process_start(self):
        with patch.object(layout.subprocess, 'run') as command, self.assertRaises(layout.Refused):
            layout.blobs(ROOT, SHA, [])
        command.assert_not_called()

    def test_candidate_digest_change_refuses(self):
        manifest = layout.read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        manifest['inputs']['app/lib/main.dart']['sha256'] = '0' * 64
        with self.assertRaisesRegex(layout.Refused, 'candidateBlobMismatch'):
            layout.verify_inputs(ROOT, manifest, copied=False)

    def test_head_blob_change_refuses_even_with_unchanged_manifest(self):
        manifest = layout.read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        real = layout.blobs
        def changed(root: Path, revision: str, paths: list[str]) -> dict[str, bytes]:
            value = real(root, revision, paths)
            if revision == 'HEAD':
                value['app/lib/main.dart'] += b'\n'
            return value
        with patch.object(layout, 'blobs', side_effect=changed), self.assertRaisesRegex(layout.Refused, 'qaCandidateBlobMismatch'):
            layout.verify_inputs(ROOT, manifest, copied=False)

    def test_actual_crlf_change_refuses_even_with_original_head(self):
        manifest = layout.read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        read = Path.read_bytes
        def changed(path: Path) -> bytes:
            raw = read(path)
            return raw.replace(b'\n', b'\r\n') if path == ROOT / 'app/lib/main.dart' else raw
        with patch.object(Path, 'read_bytes', changed), self.assertRaisesRegex(layout.Refused, 'actualInputBytesMismatch'):
            layout.verify_inputs(ROOT, manifest, copied=False)

    def test_unexpected_tracked_file_refuses(self):
        manifest = layout.read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        git = layout.git
        def changed(root: Path, *args: str) -> bytes:
            value = git(root, *args)
            return value + b'app/unexpected.dart\0' if args[0] == 'ls-files' else value
        with patch.object(layout, 'git', side_effect=changed), self.assertRaisesRegex(layout.Refused, 'trackedInventoryChanged'):
            layout.verify_inputs(ROOT, manifest, copied=False)

    def test_manifest_wrong_identity_path_or_schema_refuses(self):
        original = layout.strict_json((ROOT / 'qa/layout/candidate_layout.json').read_bytes())
        changes = [dict(original, schemaVersion=True), dict(original, checkoutPolicy='normalizeEverything')]
        for field in ['candidate', 'sdk', 'identity', 'fonts', 'sourceTreeSha256', 'requiredCases']:
            changes.append(dict(original, **{field: {}}))
        unsafe = deepcopy(original)
        unsafe['inputs']['app/../outside'] = dict(sha256='0' * 64, bytes=1)
        changes.append(unsafe)
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'manifest.json'
            for value in changes:
                path.write_text(json.dumps(value), encoding='utf-8')
                with self.subTest(keys=list(value)), self.assertRaises(layout.Refused):
                    layout.read_manifest(path)

    def test_owned_path_rejects_escape_and_symlink(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            with self.assertRaises(layout.Refused):
                layout.owned_path(root, '../outside')
            target = root / 'target'
            target.mkdir()
            link = root / 'link'
            # Mock the filesystem flag to make this independent of Windows symlink privileges.
            method = Path.is_symlink
            with patch.object(Path, 'is_symlink', lambda path: path == link or method(path)), self.assertRaises(layout.Refused):
                layout.owned_path(root, 'link/file')

    def test_generated_paths_are_closed_and_reserved_copy_is_exact(self):
        manifest = layout.read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        for relative, allowed in [('app/build/generated.tmp', True),
                                  ('app/generated.tmp', False), (layout.RESERVED, False)]:
            extra = ROOT / relative
            is_file = Path.is_file
            with self.subTest(relative=relative), \
                 self.ci_blob_bytes(), \
                 patch.object(Path, 'rglob', return_value=iter([extra])), \
                 patch.object(Path, 'is_file', lambda p: p == extra or is_file(p)):
                if allowed:
                    self.assertTrue(layout.verify_inputs(ROOT, manifest, copied=False)['verified'])
                else:
                    with self.assertRaisesRegex(layout.Refused, 'unexpectedGeneratedInput'):
                        layout.verify_inputs(ROOT, manifest, copied=False)

    def test_empty_unexpected_generated_directory_refuses(self):
        manifest = layout.read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        extra = ROOT / 'app/unexpected-empty'
        is_dir = Path.is_dir
        with self.ci_blob_bytes(), patch.object(Path, 'rglob', return_value=iter([extra])), \
             patch.object(Path, 'is_dir', lambda p: p == extra or is_dir(p)), \
             self.assertRaisesRegex(layout.Refused, 'unexpectedGeneratedDirectory'):
            layout.verify_inputs(ROOT, manifest, copied=False)


class FakeRunner:
    def __init__(self, root: Path, manifest: dict, *, failure: str = '', code: int = 7,
                 test_data: bytes | None = None, clean: bool = True):
        self.root, self.manifest = root, manifest
        self.failure, self.code = failure, code
        self.test_data, self.clean = test_data, clean
        self.calls: list[str] = []

    def run(self, args: list[str], cwd: Path, log: Path, timeout: int) -> dict:
        name = log.stem
        self.calls.append(name)
        if name == 'sdk':
            data = json.dumps(self.manifest['sdk']).encode()
        elif name == 'tests':
            data = report() if self.test_data is None else self.test_data
            assets = self.root / 'app/build/unit_test_assets'
            for relative, content in [('fonts/MaterialIcons-Regular.otf', b'm' * 2001),
                    ('assets/fonts/NotoSansSC.ttf', b'n' * 2002), ('assets/fonts/MaShanZheng.ttf', b'z' * 2003)]:
                path = assets / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(content)
        else:
            data = b'offline fixture\n'
        if name == 'pubGet':
            generated = self.root / 'app/.dart_tool'
            generated.mkdir()
            (generated / 'package_config.json').write_text('{}', encoding='utf-8')
        log.write_bytes(data)
        return dict(exitCode=self.code if name == self.failure else 0, cleaned=self.clean, elapsedSeconds=0.01)


class ExecutorTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / 'repo'
        self.sdk = Path(self.temp.name) / 'sdk'
        self.archive = Path(self.temp.name) / 'sdk.zip'
        self.archive.write_bytes(b'archive fixture')
        for path, data in [(self.sdk / 'bin/flutter.bat', b'sdk fixture'),
                (self.sdk / 'bin/cache/dart-sdk/bin/dart.exe', b'sdk fixture'),
                (self.sdk / 'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf', b'm' * 2001),
                (self.root / 'app/assets/fonts/NotoSansSC.ttf', b'n' * 2002),
                (self.root / 'app/assets/fonts/MaShanZheng.ttf', b'z' * 2003),
                (self.root / layout.HARNESS, b'harness fixture')]:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        (self.root / 'app/test').mkdir()
        self.manifest = layout.read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        self.manifest['sdk']['archiveSha256'] = layout.sha(self.archive.read_bytes())
        self.scratch = Path(self.temp.name) / 'scratch'
        self.selection = dict(phase='layout', observationEnabled=False)
        self.copied: list[bool] = []
        def verify(root: Path, manifest: dict, *, copied: bool) -> dict:
            self.copied.append(copied)
            target = root / layout.RESERVED
            if copied:
                layout.require(target.read_bytes() == (root / layout.HARNESS).read_bytes(), 'harnessCopyMismatch')
            else:
                layout.require(not target.exists(), 'reservedPathConflict')
            return dict(verified=True, copied=copied)
        self.verifier = patch.object(layout, 'verify_inputs', side_effect=verify)
        self.verifier.start()
        self.addCleanup(self.verifier.stop)

    def execute(self, runner: FakeRunner | None = None) -> tuple[dict, int]:
        return layout.execute_layout(self.root, self.manifest, self.sdk, self.archive, self.scratch,
            self.selection, runner=FakeRunner(self.root, self.manifest) if runner is None else runner)

    def test_success_checks_each_stage_and_removes_owned_copy_and_outputs(self):
        runner = FakeRunner(self.root, self.manifest)
        result, code = self.execute(runner)
        self.assertEqual(code, 0)
        self.assertTrue(result['passed'])
        self.assertEqual(runner.calls, ['sdk', 'pubGet', 'format', 'analyze', 'tests'])
        self.assertEqual([v['stage'] for v in result['checkpoints']], ['beforeCopy', 'afterPubGet', 'afterTests', 'afterRemoval'])
        self.assertEqual(self.copied, [False, True, True, True, False])
        self.assertTrue(all(result['cleanup'].values()))
        self.assertFalse((self.root / layout.RESERVED).exists())
        self.assertFalse((self.root / 'app/build').exists())
        self.assertFalse(result['observationAttempted'])
        self.assertEqual(result['observationSeconds'], 0)
        self.assertEqual(result['gap'], 'asyncCrashPreReadNotControllable')

    def test_reserved_file_conflict_never_overwrites_or_deletes_it(self):
        target = self.root / layout.RESERVED
        target.write_bytes(b'preexisting')
        result, code = self.execute()
        self.assertNotEqual(code, 0)
        self.assertEqual(target.read_bytes(), b'preexisting')
        self.assertEqual(result['failure']['code'], 'reservedPathConflict')

    def test_generated_directory_conflict_is_preserved(self):
        path = self.root / 'app/build/preexisting'
        path.parent.mkdir()
        path.write_bytes(b'keep')
        result, code = self.execute()
        self.assertNotEqual(code, 0)
        self.assertEqual(path.read_bytes(), b'keep')
        self.assertEqual(result['failure']['code'], 'generatedPathConflict')

    def test_each_command_nonzero_is_propagated_without_later_commands(self):
        names = ['sdk', 'pubGet', 'format', 'analyze', 'tests']
        for index, name in enumerate(names):
            with self.subTest(name=name):
                self.scratch = Path(self.temp.name) / ('scratch-' + name)
                runner = FakeRunner(self.root, self.manifest, failure=name, code=17)
                result, code = self.execute(runner)
                self.assertEqual(code, 17)
                self.assertFalse(result['passed'])
                self.assertEqual(runner.calls, names[:index + 1])
                self.assertEqual(result['failure']['code'], 'commandFailed')
                self.assertFalse((self.root / layout.RESERVED).exists())

    def test_failed_flutter_retains_only_the_numeric_measurement_prefix(self):
        value = case()
        value.update(completed=False, copyCalls=0, rows=value['rows'][:3])
        data = report([value], success=False)
        data += json.dumps(dict(type='error', error='private clipboard text')).encode() + b'\n'
        result, code = self.execute(FakeRunner(self.root, self.manifest, failure='tests', test_data=data))
        self.assertEqual(code, 7)
        self.assertEqual(result['cases'], [value])
        self.assertNotIn('private clipboard text', json.dumps(result))
        self.assertEqual(result['checkpoints'][-2]['stage'], 'afterTests')
        self.assertTrue(all(result['cleanup'].values()))

    def test_zero_cases_and_unclean_process_cannot_pass(self):
        result, code = self.execute(FakeRunner(self.root, self.manifest, test_data=report([])))
        self.assertNotEqual(code, 0)
        self.assertFalse(result['passed'])
        self.scratch = Path(self.temp.name) / 'scratch-unclean'
        result, code = self.execute(FakeRunner(self.root, self.manifest, clean=False))
        self.assertNotEqual(code, 0)
        self.assertFalse(result['cleanup']['processes'])

    def test_malicious_failed_measurements_are_omitted(self):
        value = dict(case(), text='private-content')
        result, code = self.execute(FakeRunner(self.root, self.manifest, failure='tests', test_data=report([value], success=False)))
        self.assertNotEqual(code, 0)
        self.assertEqual(result['cases'], [])
        self.assertEqual(result['caseEvidenceFailure'], 'invalidPartialMeasurements')
        self.assertNotIn('private-content', json.dumps(result))

    def test_sdk_archive_mismatch_stops_before_any_command(self):
        self.archive.write_bytes(b'changed')
        runner = FakeRunner(self.root, self.manifest)
        result, code = self.execute(runner)
        self.assertNotEqual(code, 0)
        self.assertEqual(runner.calls, [])
        self.assertEqual(result['failure']['code'], 'sdkArchiveMismatch')

    def test_wrong_sdk_version_stops_before_copy(self):
        runner = FakeRunner(self.root, deepcopy(self.manifest))
        runner.manifest['sdk']['frameworkRevision'] = 'b' * 40
        result, code = self.execute(runner)
        self.assertNotEqual(code, 0)
        self.assertEqual(result['failure']['code'], 'sdkVersionMismatch')
        self.assertFalse((self.root / layout.RESERVED).exists())

    def test_changed_copy_is_preserved_and_cleanup_refuses(self):
        class Changed(FakeRunner):
            def run(self, args: list[str], cwd: Path, log: Path, timeout: int) -> dict:
                status = super().run(args, cwd, log, timeout)
                if log.stem == 'tests':
                    (self.root / layout.RESERVED).write_bytes(b'changed after run')
                return status
        result, code = self.execute(Changed(self.root, self.manifest))
        self.assertNotEqual(code, 0)
        self.assertIn('copyCleanupFailed', result['cleanupFailures'])
        self.assertFalse(result['cleanup']['copyRemoved'])
        self.assertEqual((self.root / layout.RESERVED).read_bytes(), b'changed after run')

    def test_generated_cleanup_failure_refuses_success(self):
        with patch.object(layout.shutil, 'rmtree', side_effect=OSError('private path')):
            result, code = self.execute()
        self.assertNotEqual(code, 0)
        self.assertIn('generatedCleanupFailed', result['cleanupFailures'])
        self.assertNotIn('private path', json.dumps(result))

    def test_input_failure_after_failed_tests_keeps_command_as_first_failure(self):
        def verify(root: Path, manifest: dict, *, copied: bool) -> dict:
            if copied and (self.scratch / 'tests.log').exists():
                raise layout.Refused('harnessCopyMismatch')
            return dict(verified=True, copied=copied)
        with patch.object(layout, 'verify_inputs', side_effect=verify):
            result, code = self.execute(FakeRunner(self.root, self.manifest, failure='tests'))
        self.assertEqual(code, 7)
        self.assertEqual(result['failure']['code'], 'commandFailed')
        checkpoint = next(v for v in result['checkpoints'] if v['stage'] == 'afterTests')
        self.assertFalse(checkpoint['verified'])

    def test_pub_get_failure_still_verifies_inputs_and_removes_copy(self):
        result, code = self.execute(FakeRunner(self.root, self.manifest, failure='pubGet'))
        self.assertEqual(code, 7)
        self.assertEqual([v['stage'] for v in result['checkpoints']], ['beforeCopy', 'afterPubGet', 'afterRemoval'])
        self.assertTrue(result['cleanup']['copyRemoved'])

    def test_full_windows_nonzero_exit_values_are_preserved(self):
        for code in (124, 3221225786, -1):
            self.scratch = Path(self.temp.name) / ('scratch-exit-' + str(code))
            result, returned = self.execute(FakeRunner(self.root, self.manifest, failure='sdk', code=code))
            self.assertEqual(returned, code)
            self.assertEqual(result['commands'][0]['exitCode'], code)

    def test_nonzero_and_partial_measurements_survive_failed_process_cleanup(self):
        class UncleanTests(FakeRunner):
            def run(self, args: list[str], cwd: Path, log: Path, timeout: int) -> dict:
                status = super().run(args, cwd, log, timeout)
                status['cleaned'] = log.stem != 'tests'
                return status
        value = case()
        value.update(completed=False, copyCalls=0, rows=value['rows'][:3])
        runner = UncleanTests(self.root, self.manifest, failure='tests', code=17,
                              test_data=report([value], success=False))
        result, code = self.execute(runner)
        self.assertEqual(code, 17)
        self.assertEqual(result['failure']['code'], 'commandFailed')
        self.assertEqual(result['cases'], [value])
        self.assertEqual(result['commands'][-1]['exitCode'], 17)
        self.assertFalse(result['cleanup']['processes'])

    def test_observation_request_cannot_open_native_execution(self):
        self.selection['observationEnabled'] = True
        result, code = self.execute()
        self.assertNotEqual(code, 0)
        self.assertFalse(result['observationAttempted'])
        self.assertEqual(result['failure']['code'], 'observationClosed')

    def test_evidence_is_exclusive_and_contains_no_raw_log_file(self):
        result, code = self.execute()
        evidence = Path(self.temp.name) / 'evidence/layout.json'
        layout.write_exclusive(evidence, result)
        with self.assertRaises(FileExistsError):
            layout.write_exclusive(evidence, result)
        self.assertEqual([p.name for p in evidence.parent.iterdir()], ['layout.json'])
        self.assertNotIn('offline fixture', evidence.read_text(encoding='utf-8'))
        self.assertEqual(code, 0)


class JobTests(unittest.TestCase):
    def test_cleanup_failure_preserves_child_exit_and_still_closes_the_job(self):
        for exit_code in (0, 17, 124, 3221225786, -1):
            with self.subTest(exit_code=exit_code), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                job = layout.WindowsJob.__new__(layout.WindowsJob)
                job.kernel = Mock()
                job.kernel.CreateJobObjectW.return_value = 123
                job.kernel.AssignProcessToJobObject.return_value = True
                job.kernel.CloseHandle.return_value = True
                process = Mock(pid=456, _handle=789)
                process.wait.return_value = exit_code
                with patch.object(job, 'kill_on_close'), patch.object(job, 'resume'), \
                     patch.object(job, 'process_handles', side_effect=layout.Refused('jobProcessListFailed')), \
                     patch.object(layout.subprocess, 'Popen', return_value=process):
                    result = job.run(['fixture'], root, root / 'fixture.log', 10)
                self.assertEqual(result['exitCode'], exit_code)
                self.assertFalse(result['cleaned'])
                self.assertEqual(result['cleanupFailure'], 'jobProcessListFailed')
                job.kernel.CloseHandle.assert_called_once_with(123)

    def test_job_handle_close_failure_cannot_claim_cleaned_success(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            job = layout.WindowsJob.__new__(layout.WindowsJob)
            job.kernel = Mock()
            job.kernel.CreateJobObjectW.return_value = 123
            job.kernel.AssignProcessToJobObject.return_value = True
            job.kernel.CloseHandle.return_value = False
            process = Mock(pid=456, _handle=789)
            process.wait.return_value = 17
            with patch.object(job, 'kill_on_close'), patch.object(job, 'resume'), \
                 patch.object(job, 'process_handles', return_value=[]), \
                 patch.object(job, 'active', return_value=0), patch.object(job, 'drain'), \
                 patch.object(layout.subprocess, 'Popen', return_value=process):
                result = job.run(['fixture'], root, root / 'fixture.log', 10)
            self.assertEqual(result['exitCode'], 17)
            self.assertFalse(result['cleaned'])
            self.assertEqual(result['cleanupFailure'], 'jobCloseFailed')

    def test_descendant_drain_waits_for_zero_and_is_bounded(self):
        job = layout.WindowsJob.__new__(layout.WindowsJob)
        with patch.object(job, 'active', side_effect=[2, 1, 0]), patch.object(layout.time, 'sleep') as sleep:
            job.drain(123)
        self.assertEqual(sleep.call_count, 2)
        with patch.object(job, 'active', return_value=1), patch.object(layout.time, 'monotonic', side_effect=[0, 11]), \
             self.assertRaisesRegex(layout.Refused, 'ownedDescendantsRemain'):
            job.drain(123)

    @unittest.skipUnless(os.name == 'nt', 'Windows process containment requires Windows')
    def test_real_job_runs_a_scoped_child_and_closes_all_descendants(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            script = root / 'child.py'
            script.write_text('import subprocess, sys\nsubprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"])\nprint(42)\n', encoding='utf-8')
            result = layout.WindowsJob().run([sys.executable, str(script)], root, root / 'child.log', 10)
            self.assertEqual(result['exitCode'], 0)
            self.assertTrue(result['cleaned'])
            self.assertIn(b'42', (root / 'child.log').read_bytes())

    @unittest.skipUnless(os.name == 'nt', 'Windows process containment requires Windows')
    def test_real_timeout_returns_nonzero_after_scoped_cleanup(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            script = root / 'timeout.py'
            script.write_text('import time\ntime.sleep(60)\n', encoding='utf-8')
            result = layout.WindowsJob().run([sys.executable, str(script)], root, root / 'timeout.log', 1)
            self.assertEqual(result['exitCode'], 124)
            self.assertTrue(result['cleaned'])


class WorkflowTests(unittest.TestCase):
    def test_single_push_windows_job_and_fifty_minute_limit_remain(self):
        text = (ROOT / '.github/workflows/foreground.yml').read_text(encoding='utf-8')
        self.assertIn('branches: [qa/v6-foreground-12-31]', text)
        self.assertNotIn('workflow_dispatch', text)
        self.assertEqual(text.count('runs-on:'), 1)
        self.assertIn('runs-on: windows-2022', text)
        self.assertIn('timeout-minutes: 50', text)
        self.assertIn('fetch-depth: 0', text)
        self.assertIn('core.autocrlf false', text)
        self.assertIn('python -B -m unittest discover -s qa/foreground -v', text)

    def test_native_steps_are_gated_and_artifact_paths_are_separate(self):
        text = (ROOT / '.github/workflows/foreground.yml').read_text(encoding='utf-8')
        native = text[text.index('      - name: Fetch the original Windows'):]
        self.assertEqual(native.count("steps.phase.outputs.observation_enabled == 'true'"), 3)
        layout_upload = text[text.index('      - name: Retain the bounded'):text.index('      - name: Fetch the original Windows')]
        self.assertIn('diagnostic-layout-evidence/layout.json', layout_upload)
        self.assertNotIn('foreground-evidence', layout_upload)
        self.assertIn('foreground-evidence/observation.jsonl', native)
        self.assertIn('foreground-evidence/result.json', native)
        self.assertNotIn('continue-on-error', text)


if __name__ == '__main__':
    unittest.main()
