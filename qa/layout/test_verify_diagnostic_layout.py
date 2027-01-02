"""Offline regressions for the layout selector, input binding and executor."""
from __future__ import annotations

from copy import deepcopy
import errno
import json
import os
import stat
from pathlib import Path
from types import SimpleNamespace
import sys
import tempfile
import unittest
from typing import Any, Mapping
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


def input_fixture(manifest: dict, *, copied: bool) -> dict:
    evidence = dict(**layout.input_binding(manifest), mismatchCount=0, truncated=False, mismatches=[])
    return dict(verified=True, copied=copied, fileCount=layout.INPUT_COUNT,
                sourceTreeSha256=manifest['sourceTreeSha256'],
                rawInventorySha256=layout.RAW_INVENTORY_SHA256,
                harnessSha256=layout.sha(b'harness fixture'), inputEvidence=evidence)


def mismatch_fixture(manifest: dict, *, index: int = 0, data: bytes = b'changed') -> dict:
    name = sorted(manifest['inputs'])[index]
    expected = manifest['inputs'][name]
    return dict(**layout.input_binding(manifest), mismatchCount=1, truncated=False,
                mismatches=[dict(index=index, status='bytesChanged',
                    expectedBytes=expected['bytes'], expectedSha256=expected['sha256'],
                    actualBytes=len(data), actualSha256=layout.sha(data))])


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


class InputEvidenceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.manifest = layout.read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        cls.paths = sorted(cls.manifest['inputs'])
        cls.originals = layout.blobs(ROOT, cls.manifest['candidate']['commit'], cls.paths)

    def evidence(self, changes: dict[str, Any] | None = None) -> dict:
        changes = {} if changes is None else changes
        def read(root: Path, relative: str) -> bytes:
            value = changes.get(relative, self.originals[relative])
            if isinstance(value, str):
                raise layout.InputReadProblem(value)
            if isinstance(value, Exception):
                raise value
            return value
        with patch.object(layout, 'safe_input_bytes', side_effect=read):
            return layout.collect_input_evidence(ROOT, self.manifest, self.originals)

    def test_identical_bytes_bind_exact_original_manifest_and_inventory(self):
        value = self.evidence()
        self.assertEqual(value['manifestSha256'], layout.sha((ROOT / 'qa/layout/candidate_layout.json').read_bytes()))
        self.assertEqual(value['rawInventorySha256'], layout.sha(json.dumps(self.manifest['inputs'], sort_keys=True).encode('utf-8')))
        self.assertEqual(value['fileCount'], 269)
        self.assertEqual(value['ordering'], 'unicodeCodePointAscending')
        self.assertEqual(value['limit'], 32)
        self.assertEqual(value['mismatchCount'], 0)
        self.assertEqual(value['mismatches'], [])
        self.assertIs(value['truncated'], False)

    def test_raw_manifest_reencoding_and_unbound_dict_are_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            target = Path(temp) / 'manifest.json'
            target.write_text(json.dumps(self.manifest, separators=(',', ':')), encoding='utf-8')
            with self.assertRaisesRegex(layout.Refused, 'manifestBytesMismatch'):
                layout.read_manifest(target)
        with self.assertRaisesRegex(layout.Refused, 'unboundManifest'):
            layout.input_binding(dict(self.manifest))

    def test_lf_crlf_difference_keeps_expected_and_actual_raw_digests(self):
        name = next(name for name in self.paths if b'\n' in self.originals[name])
        original = self.originals[name]
        changed = original.replace(b'\n', b'\r\n')
        value = self.evidence({name: changed})
        record = value['mismatches'][0]
        self.assertEqual(value['mismatchCount'], 1)
        self.assertEqual(record['index'], self.paths.index(name))
        self.assertEqual(record['status'], 'bytesChanged')
        self.assertEqual(record['expectedBytes'], len(original))
        self.assertEqual(record['expectedSha256'], layout.sha(original))
        self.assertEqual(record['actualBytes'], len(changed))
        self.assertEqual(record['actualSha256'], layout.sha(changed))

    def test_content_change_and_multiple_files_are_sorted_by_inventory(self):
        chosen = [self.paths[-1], self.paths[2], self.paths[0]]
        changes = {name: self.originals[name] + b'private content /tmp/secret' for name in chosen}
        value = self.evidence(changes)
        self.assertEqual(value['mismatchCount'], 3)
        self.assertEqual([item['index'] for item in value['mismatches']], [0, 2, 268])
        self.assertTrue(all(item['status'] == 'bytesChanged' for item in value['mismatches']))
        output = json.dumps(value)
        for text in ['app/', '.github/', 'private content', '/tmp/secret', 'exception', 'clipboard']:
            self.assertNotIn(text, output)

    def test_missing_nonregular_pathrisk_and_readfailure_have_null_actual_values(self):
        statuses = ['missing', 'notRegular', 'pathRisk', 'readFailed']
        value = self.evidence(dict(zip(self.paths, statuses)))
        self.assertEqual(value['mismatchCount'], 4)
        self.assertEqual([item['status'] for item in value['mismatches']], statuses)
        for item in value['mismatches']:
            self.assertIsNone(item['actualBytes'])
            self.assertIsNone(item['actualSha256'])

    def test_record_cap_retains_exact_total_and_first_32_indices(self):
        for count in [0, 1, 32, 33, 269]:
            with self.subTest(count=count):
                value = self.evidence({name: 'missing' for name in self.paths[:count]})
                self.assertEqual(value['mismatchCount'], count)
                self.assertEqual([item['index'] for item in value['mismatches']], list(range(min(count, 32))))
                self.assertIs(value['truncated'], count > 32)

    def test_truncated_counts_leave_room_for_all_omitted_indices(self):
        original = self.evidence({name: 'missing' for name in self.paths})
        for count, indices in [(269, list(range(1, 33))), (33, [*range(31), 268]),
                               (268, [*range(31), 33])]:
            value = deepcopy(original)
            value['mismatchCount'] = count
            for record, index in zip(value['mismatches'], indices):
                expected = self.manifest['inputs'][self.paths[index]]
                record.update(index=index, expectedBytes=expected['bytes'], expectedSha256=expected['sha256'])
            with self.subTest(count=count, lastIndex=indices[-1]), self.assertRaises(layout.Refused):
                layout.validate_input_evidence(value, self.manifest)

    def test_invalid_indices_types_bounds_duplicates_and_order_refuse(self):
        original = self.evidence({self.paths[0]: 'missing', self.paths[1]: 'missing'})
        for index in [True, -1, 269, 1.0, '0', None, [], {}]:
            value = deepcopy(original)
            value['mismatches'][0]['index'] = index
            with self.subTest(index=index), self.assertRaises(layout.Refused):
                layout.validate_input_evidence(value, self.manifest)
        for indices in [(0, 0), (1, 0)]:
            value = deepcopy(original)
            for record, index in zip(value['mismatches'], indices):
                record['index'] = index
            with self.subTest(indices=indices), self.assertRaises(layout.Refused):
                layout.validate_input_evidence(value, self.manifest)

    def test_binding_unknown_fields_and_downgraded_evidence_refuse(self):
        original = self.evidence({self.paths[0]: 'missing'})
        for field, replacement in [('manifestSha256', '0' * 64), ('rawInventorySha256', '0' * 64),
                ('fileCount', True), ('fileCount', 268), ('limit', True), ('limit', 33),
                ('ordering', 'caseInsensitive'), ('path', 'private path')]:
            with self.subTest(field=field), self.assertRaises(layout.Refused):
                layout.validate_input_evidence(dict(original, **{field: replacement}), self.manifest)
        for field in original:
            value = deepcopy(original)
            del value[field]
            with self.subTest(removed=field), self.assertRaises(layout.Refused):
                layout.validate_input_evidence(value, self.manifest)

    def test_counts_truncation_and_list_length_are_exact(self):
        original = self.evidence({self.paths[0]: 'missing'})
        for field, replacement in [('mismatchCount', True), ('mismatchCount', -1),
                ('mismatchCount', 270), ('mismatchCount', 1.0), ('mismatchCount', '1'),
                ('mismatchCount', 0), ('mismatchCount', 2), ('truncated', True), ('truncated', 0),
                ('mismatches', []), ('mismatches', {}), ('mismatches', [*original['mismatches']] * 2)]:
            with self.subTest(field=field, replacement=replacement), self.assertRaises(layout.Refused):
                layout.validate_input_evidence(dict(original, **{field: replacement}), self.manifest)
        value = self.evidence({name: 'missing' for name in self.paths[:33]})
        value['truncated'] = False
        with self.assertRaises(layout.Refused):
            layout.validate_input_evidence(value, self.manifest)

    def test_expected_metadata_status_actual_digest_and_privacy_are_closed(self):
        original = self.evidence({self.paths[0]: b'changed'})
        for field, replacement in [('expectedBytes', True), ('expectedBytes', -1),
                ('expectedSha256', '0' * 64), ('expectedSha256', []), ('status', 'renamed'),
                ('status', {}), ('actualBytes', True), ('actualBytes', -1),
                ('actualBytes', 2**63), ('actualSha256', 'A' * 64), ('actualSha256', 'x'),
                ('actualSha256', None), ('path', 'app/private'), ('contents', 'secret'),
                ('exception', 'private error'), ('pubLog', 'private log')]:
            value = deepcopy(original)
            value['mismatches'][0][field] = replacement
            with self.subTest(field=field), self.assertRaises(layout.Refused):
                layout.validate_input_evidence(value, self.manifest)
        for status in ['missing', 'notRegular', 'pathRisk', 'readFailed']:
            value = deepcopy(original)
            value['mismatches'][0]['status'] = status
            with self.subTest(status=status), self.assertRaises(layout.Refused):
                layout.validate_input_evidence(value, self.manifest)
        value = deepcopy(original)
        value['mismatches'][0].update(actualBytes=original['mismatches'][0]['expectedBytes'],
                                      actualSha256=original['mismatches'][0]['expectedSha256'])
        with self.assertRaises(layout.Refused):
            layout.validate_input_evidence(value, self.manifest)

    def test_internal_collection_error_is_closed_and_still_refuses(self):
        with patch.object(layout, 'safe_input_bytes', side_effect=RuntimeError('private /path token')):
            with self.assertRaises(layout.InputEvidenceFailure) as caught:
                layout.verify_inputs(ROOT, self.manifest, copied=False)
        self.assertEqual(str(caught.exception), 'inputEvidenceCollectionFailed')
        reads = iter([b'already mismatched', RuntimeError('private later error')])
        def read(root: Path, relative: str) -> bytes:
            value = next(reads)
            if isinstance(value, Exception):
                raise value
            return value
        with patch.object(layout, 'safe_input_bytes', side_effect=read):
            with self.assertRaises(layout.InputEvidenceFailure) as partial:
                layout.verify_inputs(ROOT, self.manifest, copied=False)
        self.assertEqual(str(partial.exception), 'inputEvidenceCollectionFailed')
        self.assertFalse(hasattr(partial.exception, 'evidence'))


class SafeInputTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / 'app').mkdir()
        self.path = self.root / 'app/input'

    def test_regular_file_read_preserves_exact_raw_bytes(self):
        raw = b'line1\r\nline2\n\x00'
        self.path.write_bytes(raw)
        self.assertEqual(layout.safe_input_bytes(self.root, 'app/input'), raw)

    def test_deletion_and_directory_are_classified_without_digest_read(self):
        for directory, status in [(False, 'missing'), (True, 'notRegular')]:
            if directory:
                self.path.mkdir()
            with self.subTest(directory=directory), patch.object(Path, 'read_bytes') as read:
                with self.assertRaises(layout.InputReadProblem) as caught:
                    layout.safe_input_bytes(self.root, 'app/input')
                self.assertEqual(caught.exception.status, status)
                read.assert_not_called()

    def test_unsafe_relative_paths_never_open_any_input(self):
        for relative in ['../outside', '/app/input', 'app/../input', 'app//input',
                         'app\\input', 'app\ninput', 'app\rinput', 'app\0input', 'C:/input']:
            with self.subTest(relative=relative), patch.object(layout, 'windows_input_bytes') as read:
                with self.assertRaises(layout.InputReadProblem) as caught:
                    layout.safe_input_bytes(self.root, relative)
                self.assertEqual(caught.exception.status, 'pathRisk')
                read.assert_not_called()

    def test_final_symlink_or_reparse_and_ancestor_reparse_are_never_read(self):
        self.path.write_bytes(b'safe')
        real = Path.lstat
        for risky, mode, attributes in [(self.path, stat.S_IFLNK, 0),
                (self.path, stat.S_IFREG, 0x400), (self.root / 'app', stat.S_IFDIR, 0x400)]:
            def metadata(path: Path) -> Any:
                if path == risky:
                    return SimpleNamespace(st_mode=mode, st_file_attributes=attributes, st_nlink=1)
                return real(path)
            with self.subTest(risky=risky, mode=mode), patch.object(Path, 'lstat', metadata), \
                 patch.object(Path, 'read_bytes') as read:
                with self.assertRaises(layout.InputReadProblem) as caught:
                    layout.safe_input_bytes(self.root, 'app/input')
                self.assertEqual(caught.exception.status, 'pathRisk')
                read.assert_not_called()

    def test_hardlinks_and_non_directory_ancestor_refuse_without_read(self):
        self.path.write_bytes(b'safe')
        real = Path.lstat
        for risky, mode, links in [(self.path, stat.S_IFREG, 2),
                                   (self.root / 'app', stat.S_IFREG, 1)]:
            def metadata(path: Path) -> Any:
                return SimpleNamespace(st_mode=mode, st_file_attributes=0, st_nlink=links) if path == risky else real(path)
            with self.subTest(risky=risky), patch.object(Path, 'lstat', metadata), \
                 patch.object(Path, 'read_bytes') as read:
                with self.assertRaises(layout.InputReadProblem) as caught:
                    layout.safe_input_bytes(self.root, 'app/input')
                self.assertEqual(caught.exception.status, 'pathRisk')
                read.assert_not_called()

    def test_safe_read_error_has_closed_status_without_exception_text(self):
        self.path.write_bytes(b'safe')
        with patch.object(Path, 'read_bytes', side_effect=PermissionError(errno.EACCES, 'private /path')):
            with self.assertRaises(layout.InputReadProblem) as caught:
                layout.safe_input_bytes(self.root, 'app/input')
        self.assertEqual(caught.exception.status, 'readFailed')
        self.assertNotIn('private', str(caught.exception))

    def test_windows_pinned_handles_reject_reparse_race_and_close_all_handles(self):
        self.path.write_bytes(b'safe')
        count = len(self.path.absolute().parents) + 1
        for reparse in (False, True):
            kernel = Mock()
            kernel.CreateFileW.side_effect = list(range(1, count + 1))
            def information(handle: int, pointer: Any) -> bool:
                info = pointer._obj
                info.attributes = (0x400 if reparse else 0) if handle == count else 0x10
                info.links = 1
                return True
            kernel.GetFileInformationByHandle.side_effect = information
            kernel.GetFileType.return_value = 1
            kernel.CloseHandle.return_value = True
            with self.subTest(reparse=reparse), patch.object(layout.c, 'WinDLL', return_value=kernel, create=True), \
                 patch.object(Path, 'read_bytes', side_effect=PermissionError(errno.EACCES, 'private /path')) as read:
                with self.assertRaises(layout.InputReadProblem) as caught:
                    layout.safe_input_bytes(self.root, 'app/input')
                self.assertEqual(caught.exception.status, 'pathRisk' if reparse else 'readFailed')
                self.assertEqual(read.call_count, 0 if reparse else 1)
            self.assertEqual(kernel.CloseHandle.call_count, count)
            self.assertEqual([call.args[2] for call in kernel.CreateFileW.call_args_list], [1] * count)
            self.assertEqual([call.args[5] for call in kernel.CreateFileW.call_args_list], [0x02200000] * count)


class FakeRunner:
    def __init__(self, root: Path, manifest: dict, *, failure: str = '', code: int = 7,
                 test_data: bytes | None = None, clean: bool = True):
        self.root, self.manifest = root, manifest
        self.failure, self.code = failure, code
        self.test_data, self.clean = test_data, clean
        self.calls: list[str] = []
        self.invocations: list[dict[str, Any]] = []

    def run(self, args: list[str], cwd: Path, log: Path, timeout: int, *,
            env: Mapping[str, str] | None = None) -> dict:
        name = log.stem
        self.calls.append(name)
        self.invocations.append(dict(stage=name, args=list(args), cwd=cwd, timeout=timeout,
            env=None if env is None else dict(env)))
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
                (self.sdk / 'bin/cache/flutter.version.json', b'{"flutterVersion":"3.50.3","frameworkVersion":"3.50.3"}\n'),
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
            return input_fixture(manifest, copied=copied)
        self.verify_fixture = verify
        self.real_verify_inputs = layout.verify_inputs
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
            def run(self, args: list[str], cwd: Path, log: Path, timeout: int, *,
            env: Mapping[str, str] | None = None) -> dict:
                status = super().run(args, cwd, log, timeout, env=env)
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
            return input_fixture(manifest, copied=copied)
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
            def run(self, args: list[str], cwd: Path, log: Path, timeout: int, *,
            env: Mapping[str, str] | None = None) -> dict:
                status = super().run(args, cwd, log, timeout, env=env)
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


    def verify_after(self, name: str, error: Exception):
        def verify(root: Path, manifest: dict, *, copied: bool) -> dict:
            if (self.scratch / (name + '.log')).exists():
                raise error
            return self.verify_fixture(root, manifest, copied=copied)
        return patch.object(layout, 'verify_inputs', side_effect=verify)

    def test_pub_get_mutation_keeps_two_bounded_checkpoints_and_blocks_later_commands(self):
        changed = b'private changed font content'
        evidence = mismatch_fixture(self.manifest, index=2, data=changed)
        target = self.root / 'app/assets/fonts/NotoSansSC.ttf'
        class Changed(FakeRunner):
            def run(self, args: list[str], cwd: Path, log: Path, timeout: int, *,
            env: Mapping[str, str] | None = None) -> dict:
                status = super().run(args, cwd, log, timeout, env=env)
                if log.stem == 'pubGet':
                    target.write_bytes(changed)
                return status
        runner = Changed(self.root, self.manifest)
        with self.verify_after('pubGet', layout.InputMismatch(evidence)):
            result, code = self.execute(runner)
        self.assertEqual(code, 1)
        self.assertEqual(runner.calls, ['sdk', 'pubGet'])
        self.assertEqual(result['commands'][-1]['exitCode'], 0)
        self.assertEqual(result['failure'], dict(stage='pubGet', code='actualInputBytesMismatch'))
        self.assertEqual([item['stage'] for item in result['checkpoints']], ['beforeCopy', 'afterPubGet', 'afterRemoval'])
        for checkpoint in result['checkpoints'][1:]:
            self.assertFalse(checkpoint['verified'])
            self.assertEqual(checkpoint['inputEvidence'], evidence)
        self.assertEqual(result['inputEvidenceFailures'], [])
        self.assertIn('finalInputVerificationFailed', result['cleanupFailures'])
        self.assertEqual(target.read_bytes(), changed)
        self.assertEqual(result['cases'], [])
        self.assertFalse(result['observationAttempted'])
        self.assertNotIn('private changed', json.dumps(result))

    def test_command_failure_exit_and_final_mismatch_remain_independent(self):
        evidence = mismatch_fixture(self.manifest)
        runner = FakeRunner(self.root, self.manifest, failure='pubGet', code=17)
        with self.verify_after('pubGet', layout.InputMismatch(evidence)):
            result, code = self.execute(runner)
        self.assertEqual(code, 17)
        self.assertEqual(result['failure'], dict(stage='pubGet', code='commandFailed'))
        self.assertEqual(result['commands'][-1]['exitCode'], 17)
        self.assertEqual(result['checkpoints'][-1]['inputEvidence'], evidence)
        self.assertIn('finalInputVerificationFailed', result['cleanupFailures'])
        self.assertEqual(runner.calls, ['sdk', 'pubGet'])

    def test_first_error_exit_final_failure_and_collection_failure_are_all_retained(self):
        evidence = mismatch_fixture(self.manifest)
        def verify(root: Path, manifest: dict, *, copied: bool) -> dict:
            if (self.scratch / 'pubGet.log').exists():
                if copied:
                    raise layout.InputMismatch(evidence)
                raise layout.InputEvidenceFailure()
            return self.verify_fixture(root, manifest, copied=copied)
        runner = FakeRunner(self.root, self.manifest, failure='pubGet', code=17)
        with patch.object(layout, 'verify_inputs', side_effect=verify):
            result, code = self.execute(runner)
        self.assertEqual(code, 17)
        self.assertEqual(result['failure'], dict(stage='pubGet', code='commandFailed'))
        self.assertEqual(result['commands'][-1]['exitCode'], 17)
        self.assertEqual(result['checkpoints'][-2]['inputEvidence'], evidence)
        self.assertEqual(result['checkpoints'][-1], dict(stage='afterRemoval', verified=False,
            code='inputEvidenceCollectionFailed', inputEvidence=None))
        self.assertEqual(result['inputEvidenceFailures'], [dict(stage='afterRemoval', code='inputEvidenceCollectionFailed')])
        self.assertIn('finalInputVerificationFailed', result['cleanupFailures'])
        self.assertEqual(runner.calls, ['sdk', 'pubGet'])

    def test_real_verifier_collects_mutated_bytes_and_stops_executor(self):
        paths = sorted(self.manifest['inputs'])
        original = layout.blobs(ROOT, self.manifest['candidate']['commit'], paths)
        name = 'app/tool/render_local_test.dart'
        changed = original[name] + b'private mutation'
        def verify(root: Path, manifest: dict, *, copied: bool) -> dict:
            if not (self.scratch / 'pubGet.log').exists():
                return self.verify_fixture(root, manifest, copied=copied)
            def read(root: Path, relative: str) -> bytes:
                return changed if relative == name else original[relative]
            with patch.object(layout, 'repository_root'), patch.object(layout, 'blobs', return_value=original), \
                 patch.object(layout, 'git', return_value=('\0'.join(paths) + '\0').encode()), \
                 patch.object(layout, 'safe_input_bytes', side_effect=read):
                return self.real_verify_inputs(root, manifest, copied=copied)
        runner = FakeRunner(self.root, self.manifest)
        with patch.object(layout, 'verify_inputs', side_effect=verify):
            result, code = self.execute(runner)
        self.assertEqual(code, 1)
        self.assertEqual(result['failure']['code'], 'actualInputBytesMismatch')
        record = result['checkpoints'][-2]['inputEvidence']['mismatches'][0]
        self.assertEqual(record['index'], paths.index(name))
        self.assertEqual(record['actualSha256'], layout.sha(changed))
        self.assertEqual(record['actualBytes'], len(changed))
        self.assertEqual(runner.calls, ['sdk', 'pubGet'])
        self.assertNotIn('private mutation', json.dumps(result))

    def test_collection_failure_is_separate_fail_closed_and_never_contains_exception(self):
        runner = FakeRunner(self.root, self.manifest, failure='pubGet', code=3221225786)
        with self.verify_after('pubGet', layout.InputEvidenceFailure()):
            result, code = self.execute(runner)
        self.assertEqual(code, 3221225786)
        self.assertEqual(result['failure']['code'], 'commandFailed')
        self.assertEqual(result['inputEvidenceFailures'], [
            dict(stage='afterPubGet', code='inputEvidenceCollectionFailed'),
            dict(stage='afterRemoval', code='inputEvidenceCollectionFailed')])
        self.assertTrue(all(item['inputEvidence'] is None for item in result['checkpoints'][1:]))
        self.assertFalse(result['passed'])
        self.assertEqual(runner.calls, ['sdk', 'pubGet'])
        self.assertIn('finalInputVerificationFailed', result['cleanupFailures'])

    def test_collection_failure_after_zero_exit_cannot_pass(self):
        runner = FakeRunner(self.root, self.manifest)
        with self.verify_after('pubGet', layout.InputEvidenceFailure()):
            result, code = self.execute(runner)
        self.assertEqual(code, 1)
        self.assertFalse(result['passed'])
        self.assertEqual(result['failure']['code'], 'inputEvidenceCollectionFailed')
        self.assertEqual(result['commands'][-1]['exitCode'], 0)
        self.assertEqual(runner.calls, ['sdk', 'pubGet'])

    def test_before_copy_mismatch_emits_initial_and_final_evidence_without_commands(self):
        evidence = mismatch_fixture(self.manifest)
        runner = FakeRunner(self.root, self.manifest)
        with patch.object(layout, 'verify_inputs', side_effect=layout.InputMismatch(evidence)):
            result, code = self.execute(runner)
        self.assertEqual(code, 1)
        self.assertEqual(runner.calls, [])
        self.assertEqual(result['failure'], dict(stage='inputs', code='actualInputBytesMismatch'))
        self.assertEqual([item['stage'] for item in result['checkpoints']], ['beforeCopy', 'afterRemoval'])
        self.assertEqual(result['checkpoints'][0]['inputEvidence'], evidence)
        self.assertFalse((self.root / layout.RESERVED).exists())

    def test_post_copy_failure_is_published_once_and_blocks_pub_get(self):
        evidence = mismatch_fixture(self.manifest)
        def verify(root: Path, manifest: dict, *, copied: bool) -> dict:
            if copied:
                raise layout.InputMismatch(evidence)
            return self.verify_fixture(root, manifest, copied=copied)
        runner = FakeRunner(self.root, self.manifest)
        with patch.object(layout, 'verify_inputs', side_effect=verify):
            result, code = self.execute(runner)
        self.assertEqual(code, 1)
        self.assertEqual(runner.calls, ['sdk'])
        self.assertEqual(result['failure']['stage'], 'copy')
        self.assertEqual([item['stage'] for item in result['checkpoints']], ['beforeCopy', 'afterCopy', 'afterRemoval'])
        self.assertEqual(result['checkpoints'][1]['inputEvidence'], evidence)
        self.assertTrue(result['cleanup']['copyRemoved'])

    def test_final_only_mismatch_has_its_own_failure_and_cannot_pass(self):
        evidence = mismatch_fixture(self.manifest)
        def verify(root: Path, manifest: dict, *, copied: bool) -> dict:
            if not copied and (self.scratch / 'tests.log').exists():
                raise layout.InputMismatch(evidence)
            return self.verify_fixture(root, manifest, copied=copied)
        with patch.object(layout, 'verify_inputs', side_effect=verify):
            result, code = self.execute()
        self.assertEqual(code, 1)
        self.assertFalse(result['passed'])
        self.assertEqual(result['failure'], dict(stage='finalInputs', code='actualInputBytesMismatch'))
        self.assertEqual(result['checkpoints'][-1]['inputEvidence'], evidence)
        self.assertIn('finalInputVerificationFailed', result['cleanupFailures'])

    def test_missing_evidence_from_verifier_is_collection_failure(self):
        with patch.object(layout, 'verify_inputs', return_value=dict(verified=True, copied=False)):
            result, code = self.execute()
        self.assertEqual(code, 1)
        self.assertFalse(result['passed'])
        self.assertEqual(result['failure']['code'], 'inputEvidenceCollectionFailed')
        self.assertEqual(result['inputEvidenceFailures'][0]['stage'], 'beforeCopy')

    def test_checkpoint_boundaries_require_commands_and_stop_after_input_refusal(self):
        original, code = self.execute()
        self.assertEqual(code, 0)
        for keep in (0, 1, 4):
            value = deepcopy(original)
            value.update(passed=False, failure=dict(stage='inputs', code='operationFailed'))
            value['commands'] = value['commands'][:keep]
            with self.subTest(commands=keep), self.assertRaises(layout.Refused):
                layout.validate_layout_result(value, self.manifest)
        evidence = mismatch_fixture(self.manifest)
        value = deepcopy(original)
        value.update(passed=False, commands=[], cases=[],
                     failure=dict(stage='inputs', code='actualInputBytesMismatch'))
        value['checkpoints'] = [dict(stage='beforeCopy', verified=False,
            code='actualInputBytesMismatch', inputEvidence=evidence),
            dict(stage='afterPubGet', **input_fixture(self.manifest, copied=True)),
            value['checkpoints'][-1]]
        with self.assertRaises(layout.Refused):
            layout.validate_layout_result(value, self.manifest)

    def test_failed_process_cleanup_prevents_later_commands_in_results(self):
        original, code = self.execute()
        self.assertEqual(code, 0)
        for index in range(4):
            value = deepcopy(original)
            value.update(passed=False, failure=dict(stage=value['commands'][index]['stage'],
                                                    code='commandCleanupFailed'))
            value['commands'][index]['cleaned'] = False
            value['cleanup']['processes'] = False
            with self.subTest(command=index), self.assertRaises(layout.Refused):
                layout.validate_layout_result(value, self.manifest)

    def test_result_marker_stripping_downgrade_and_unknown_fields_refuse(self):
        original, code = self.execute()
        self.assertEqual(code, 0)
        for field in ['inputEvidenceVersion', 'inputEvidenceFailures']:
            value = deepcopy(original)
            del value[field]
            with self.subTest(field=field), self.assertRaises(layout.Refused):
                layout.validate_layout_result(value, self.manifest)
        for field, replacement in [('inputEvidenceVersion', True), ('inputEvidenceVersion', 0),
                ('inputEvidenceVersion', 2), ('inputEvidenceFailures', None), ('path', 'private path'),
                ('pubLog', 'private pub output')]:
            with self.subTest(field=field), self.assertRaises(layout.Refused):
                layout.validate_layout_result(dict(original, **{field: replacement}), self.manifest)
        for checkpoint in original['checkpoints']:
            for field in ['inputEvidence', 'verified']:
                value = deepcopy(original)
                del value['checkpoints'][original['checkpoints'].index(checkpoint)][field]
                with self.subTest(stage=checkpoint['stage'], field=field), self.assertRaises(layout.Refused):
                    layout.validate_layout_result(value, self.manifest)

    def test_result_checkpoint_order_failure_markers_and_privacy_are_strict(self):
        with self.verify_after('pubGet', layout.InputEvidenceFailure()):
            original, _ = self.execute()
        versions = []
        for change in ['order', 'duplicate', 'missingCheckpoint', 'missingFailure', 'missingFirst',
                       'missingCleanup', 'extraFailure', 'success']:
            value = deepcopy(original)
            if change == 'order':
                value['checkpoints'].reverse()
            elif change == 'duplicate':
                value['checkpoints'].append(value['checkpoints'][-1])
            elif change == 'missingFailure':
                value['inputEvidenceFailures'] = []
            elif change == 'missingCheckpoint':
                value['checkpoints'].pop(0)
            elif change == 'missingFirst':
                del value['failure']
            elif change == 'missingCleanup':
                value['cleanupFailures'] = []
            elif change == 'extraFailure':
                value['inputEvidenceFailures'][0]['path'] = 'private path'
            else:
                value['passed'] = True
            versions.append(value)
        for value in versions:
            with self.subTest(value=value), self.assertRaises(layout.Refused):
                layout.validate_layout_result(value, self.manifest)
        for container in ['failure', 'workflow', 'cleanup']:
            value = deepcopy(original)
            value[container]['path'] = 'private path'
            with self.subTest(container=container), self.assertRaises(layout.Refused):
                layout.validate_layout_result(value, self.manifest)
        with tempfile.TemporaryDirectory() as temp:
            value = deepcopy(original)
            value['checkpoints'][0]['exception'] = 'private exception'
            target = Path(temp) / 'evidence.json'
            with self.assertRaises(layout.Refused):
                layout.write_exclusive(target, value)
            self.assertFalse(target.exists())

    def test_context_failure_requires_new_version_and_closed_codes(self):
        value: dict[str, Any] = dict(schemaVersion=1, evidenceRole='layoutOnly', passed=False,
            observationAttempted=False, observationSeconds=0, inputEvidenceVersion=1, dependencyPreparationVersion=1,
            inputEvidenceFailures=[], checkpoints=[], failure=dict(stage='context', code='operationFailed'))
        self.assertIs(layout.validate_layout_result(value), value)
        for field, replacement in [('inputEvidenceVersion', None), ('checkpoints', [{}]),
                ('inputEvidenceFailures', [{}]), ('exception', 'private exception')]:
            with self.subTest(field=field), self.assertRaises(layout.Refused):
                layout.validate_layout_result(dict(value, **{field: replacement}))
        value['failure']['code'] = '/private/path'
        with self.assertRaises(layout.Refused):
            layout.validate_layout_result(value)
        self.assertEqual(layout.safe_failure_code(layout.Refused('/private/path')), 'operationFailed')

    def test_preparation_uses_bound_dart_and_only_child_environment_override(self):
        inherited = dict(os.environ)
        inherited.update(FLUTTER_ROOT='private wrong root', flutter_root='private alias',
                         Flutter_Root='private second alias', PUB_CACHE='private cache',
                         PUB_ENVIRONMENT='existing-context', QA_LAYOUT_SENTINEL='kept')
        original = dict(inherited)
        runner = FakeRunner(self.root, self.manifest)
        with patch.object(layout.os, 'environ', inherited):
            result, code = self.execute(runner)
        self.assertEqual(code, 0)
        self.assertEqual(inherited, original)
        self.assertEqual(result['dependencyPreparationVersion'], 1)
        self.assertEqual(runner.calls, ['sdk', 'pubGet', 'format', 'analyze', 'tests'])
        calls = runner.invocations
        self.assertEqual(calls[1]['args'], [str(self.sdk.resolve() / 'bin/cache/dart-sdk/bin/dart.exe'),
                                         'pub', 'get', '--enforce-lockfile'])
        self.assertTrue(all(call['cwd'] == self.root / 'app' for call in calls))
        expected = {key: value for key, value in original.items() if key.upper() != 'FLUTTER_ROOT'}
        expected['FLUTTER_ROOT'] = str(self.sdk.resolve())
        self.assertEqual(calls[1]['env'], expected)
        self.assertTrue(all(call['env'] is None for index, call in enumerate(calls) if index != 1))
        self.assertEqual(calls[2]['args'], [str(self.sdk.resolve() / 'bin/cache/dart-sdk/bin/dart.exe'),
            'format', '--output=none', '--set-exit-if-changed', layout.RESERVED[4:]])
        self.assertEqual(calls[3]['args'], [str(self.sdk.resolve() / 'bin/flutter.bat'),
                                         'analyze', '--no-pub', layout.RESERVED[4:]])
        self.assertEqual(calls[4]['args'][:5], [str(self.sdk.resolve() / 'bin/flutter.bat'),
            'test', '--no-pub', layout.RESERVED[4:], '--reporter=json'])
        self.assertEqual(calls[4]['timeout'], 600)
        public = json.dumps(result)
        for value in ('private wrong root', 'private alias', 'private cache', str(self.sdk.resolve())):
            self.assertNotIn(value, public)

    def test_cache_version_missing_invalid_duplicate_and_wrong_values_refuse_before_copy(self):
        cache = self.sdk / 'bin/cache/flutter.version.json'
        variants = [None, b'{', b'[]', b'null', b'{}', b'{"flutterVersion":true}',
            b'{"flutterVersion":3.50}', b'{"flutterVersion":null}', b'{"flutterVersion":[]}',
            b'{"flutterVersion":{}}', b'{"flutterVersion":"3.50.4"}',
            b'{"flutterVersion":"3.50.3","flutterVersion":"3.50.3"}',
            b'{"frameworkVersion":"3.50.3","flutterVersion":"wrong"}']
        for index, raw in enumerate(variants):
            with self.subTest(index=index):
                cache.unlink(missing_ok=True)
                if raw is not None:
                    cache.write_bytes(raw)
                self.scratch = Path(self.temp.name) / ('cache-failure-' + str(index))
                runner = FakeRunner(self.root, self.manifest)
                result, code = self.execute(runner)
                self.assertNotEqual(code, 0)
                self.assertEqual(result['failure']['stage'], 'sdk')
                self.assertEqual(runner.calls, ['sdk'])
                self.assertEqual([item['stage'] for item in result['checkpoints']], ['beforeCopy', 'afterRemoval'])
                self.assertFalse((self.root / layout.RESERVED).exists())
                self.assertEqual(self.copied[-2:], [False, False])
                self.assertEqual(cache.exists(), raw is not None)
                if raw is not None:
                    self.assertEqual(cache.read_bytes(), raw)
                self.assertEqual(result['dependencyPreparationVersion'], 1)

    def test_cache_allows_normal_extra_keys_without_rewriting_sdk(self):
        cache = self.sdk / 'bin/cache/flutter.version.json'
        raw = b'{"flutterVersion":"3.50.3","frameworkVersion":"unused","channel":"stable"}\r\n'
        cache.write_bytes(raw)
        before = {path.relative_to(self.sdk): path.read_bytes() for path in self.sdk.rglob('*') if path.is_file()}
        result, code = self.execute()
        self.assertEqual(code, 0)
        self.assertTrue(result['passed'])
        self.assertEqual({path.relative_to(self.sdk): path.read_bytes() for path in self.sdk.rglob('*') if path.is_file()}, before)

    def test_cache_read_failure_preserves_file_and_refuses_before_copy(self):
        cache = self.sdk / 'bin/cache/flutter.version.json'
        raw = cache.read_bytes()
        read = Path.read_bytes
        def guarded(path: Path) -> bytes:
            if path == cache:
                raise PermissionError('private cache read failure')
            return read(path)
        runner = FakeRunner(self.root, self.manifest)
        with patch.object(Path, 'read_bytes', guarded):
            result, code = self.execute(runner)
        self.assertEqual(code, 1)
        self.assertEqual(result['failure'], dict(stage='sdk', code='operationFailed'))
        self.assertEqual(runner.calls, ['sdk'])
        self.assertFalse((self.root / layout.RESERVED).exists())
        self.assertEqual(cache.read_bytes(), raw)
        self.assertNotIn('private cache read failure', json.dumps(result))

    def test_environment_construction_failure_stays_in_sdk_stage_without_pub_checkpoint(self):
        class BrokenEnvironment:
            def keys(self):
                raise RuntimeError('private inherited environment')
        runner = FakeRunner(self.root, self.manifest)
        with patch.object(layout.os, 'environ', BrokenEnvironment()):
            result, code = self.execute(runner)
        self.assertEqual(code, 1)
        self.assertEqual(result['failure'], dict(stage='sdk', code='operationFailed'))
        self.assertEqual(runner.calls, ['sdk'])
        self.assertEqual([item['stage'] for item in result['checkpoints']], ['beforeCopy', 'afterRemoval'])
        self.assertFalse((self.root / layout.RESERVED).exists())
        self.assertNotIn('private inherited environment', json.dumps(result))

    def test_invalid_inherited_environment_refuses_before_copy(self):
        for index, invalid in enumerate([{'BAD': 'value\x00'}, {'BAD\x00': 'value'},
                {'BAD=KEY': 'value'}, {'': 'value'}, {'BAD': 1}, {1: 'value'}]):
            inherited: dict[Any, Any] = dict(os.environ)
            inherited.update(invalid)
            original = dict(inherited)
            self.scratch = Path(self.temp.name) / ('invalid-env-' + str(index))
            runner = FakeRunner(self.root, self.manifest)
            with self.subTest(index=index), patch.object(layout.os, 'environ', inherited):
                result, code = self.execute(runner)
            self.assertEqual(code, 1)
            self.assertEqual(result['failure'], dict(stage='sdk', code='invalidChildEnvironment'))
            self.assertEqual(runner.calls, ['sdk'])
            self.assertEqual(inherited, original)
            self.assertFalse((self.root / layout.RESERVED).exists())

    def test_missing_pub_usage_marker_remains_absent_in_child_and_parent(self):
        inherited = {key: value for key, value in os.environ.items()
                     if key.upper() not in ('PUB_ENVIRONMENT', 'FLUTTER_ROOT')}
        original = dict(inherited)
        runner = FakeRunner(self.root, self.manifest)
        with patch.object(layout.os, 'environ', inherited):
            result, code = self.execute(runner)
        self.assertEqual(code, 0)
        self.assertEqual(inherited, original)
        self.assertNotIn('PUB_ENVIRONMENT', runner.invocations[1]['env'])
        self.assertEqual(runner.invocations[1]['env']['FLUTTER_ROOT'], str(self.sdk.resolve()))
        self.assertFalse(result['observationAttempted'])

    def test_pub_exit_cleanup_and_final_input_failure_leave_parent_environment_unchanged(self):
        inherited = dict(os.environ, FLUTTER_ROOT='private inherited root')
        original = dict(inherited)
        evidence = mismatch_fixture(self.manifest, index=250)
        for value in (17, 124, 3221225786, -1):
            for clean in (True, False):
                self.scratch = Path(self.temp.name) / ('pub-env-' + str(value) + '-' + str(clean))
                class PubCleanup(FakeRunner):
                    def run(self, args, cwd, log, timeout, *, env=None):
                        status = super().run(args, cwd, log, timeout, env=env)
                        if log.stem == 'pubGet' and not clean:
                            status.update(cleaned=False, cleanupFailure='jobProcessListFailed')
                        return status
                runner = PubCleanup(self.root, self.manifest, failure='pubGet', code=value)
                with self.subTest(exitCode=value, clean=clean), patch.object(layout.os, 'environ', inherited), \
                     self.verify_after('pubGet', layout.InputMismatch(evidence)):
                    result, code = self.execute(runner)
                self.assertEqual(code, value)
                self.assertEqual(result['failure'], dict(stage='pubGet', code='commandFailed'))
                self.assertEqual(result['commands'][-1]['exitCode'], value)
                self.assertEqual(result['commands'][-1]['cleaned'], clean)
                self.assertEqual(result['checkpoints'][-2]['inputEvidence'], evidence)
                self.assertEqual(result['checkpoints'][-1]['inputEvidence'], evidence)
                self.assertIn('finalInputVerificationFailed', result['cleanupFailures'])
                self.assertEqual(runner.calls, ['sdk', 'pubGet'])
                self.assertEqual(inherited, original)
                self.assertEqual(runner.invocations[1]['env']['FLUTTER_ROOT'], str(self.sdk.resolve()))

    def test_pub_start_failure_is_not_retried_without_the_environment(self):
        inherited = dict(os.environ, FLUTTER_ROOT='private inherited root')
        original = dict(inherited)
        class StartFailure(FakeRunner):
            def run(self, args, cwd, log, timeout, *, env=None):
                if log.stem == 'pubGet':
                    self.calls.append('pubGet')
                    self.invocations.append(dict(env=env))
                    raise TypeError('private startup failure')
                return super().run(args, cwd, log, timeout, env=env)
        runner = StartFailure(self.root, self.manifest)
        with patch.object(layout.os, 'environ', inherited):
            result, code = self.execute(runner)
        self.assertEqual(code, 1)
        self.assertEqual(result['failure'], dict(stage='pubGet', code='commandExecutionFailed'))
        self.assertEqual(result['commands'][-1], dict(stage='pubGet', exitCode=1, cleaned=False))
        self.assertEqual(runner.calls, ['sdk', 'pubGet'])
        self.assertEqual(runner.invocations[1]['env']['FLUTTER_ROOT'], str(self.sdk.resolve()))
        self.assertEqual([item['stage'] for item in result['checkpoints']], ['beforeCopy', 'afterPubGet', 'afterRemoval'])
        self.assertEqual(inherited, original)
        self.assertNotIn('private startup failure', json.dumps(result))

    def test_known_windows_generation_mutations_remain_bounded_and_unrestored(self):
        paths = sorted(self.manifest['inputs'])
        original = layout.blobs(ROOT, self.manifest['candidate']['commit'], paths)
        changed = {paths[index]: original[paths[index]] + b'private plugin mutation' for index in (250, 252)}
        for name in changed:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(original[name])
        safe_read = layout.safe_input_bytes
        def verify(root: Path, manifest: dict, *, copied: bool) -> dict:
            if not (self.scratch / 'pubGet.log').exists():
                return self.verify_fixture(root, manifest, copied=copied)
            def read(root: Path, relative: str) -> bytes:
                return safe_read(root, relative) if relative in changed else original[relative]
            with patch.object(layout, 'repository_root'), patch.object(layout, 'blobs', return_value=original), \
                 patch.object(layout, 'git', return_value=('\0'.join(paths) + '\0').encode()), \
                 patch.object(layout, 'safe_input_bytes', side_effect=read):
                return self.real_verify_inputs(root, manifest, copied=copied)
        class Mutation(FakeRunner):
            def run(self, args, cwd, log, timeout, *, env=None):
                status = super().run(args, cwd, log, timeout, env=env)
                if log.stem == 'pubGet':
                    for name, data in changed.items():
                        (self.root / name).write_bytes(data)
                return status
        runner = Mutation(self.root, self.manifest)
        with patch.object(layout, 'verify_inputs', side_effect=verify):
            result, code = self.execute(runner)
        self.assertEqual(code, 1)
        self.assertEqual(runner.calls, ['sdk', 'pubGet'])
        self.assertEqual(result['failure'], dict(stage='pubGet', code='actualInputBytesMismatch'))
        for checkpoint in result['checkpoints'][1:]:
            evidence = checkpoint['inputEvidence']
            self.assertEqual(evidence['mismatchCount'], 2)
            self.assertFalse(evidence['truncated'])
            self.assertEqual([item['index'] for item in evidence['mismatches']], [250, 252])
            self.assertEqual([item['status'] for item in evidence['mismatches']], ['bytesChanged', 'bytesChanged'])
            for item in evidence['mismatches']:
                self.assertEqual(item['actualSha256'], layout.sha(changed[paths[item['index']]]))
        for name, data in changed.items():
            self.assertEqual((self.root / name).read_bytes(), data)
        self.assertEqual(result['cases'], [])
        self.assertIn('finalInputVerificationFailed', result['cleanupFailures'])
        self.assertNotIn('private plugin mutation', json.dumps(result))

    def test_preparation_marker_rejects_missing_types_unknown_fields_and_joint_downgrades(self):
        original, code = self.execute()
        self.assertEqual(code, 0)
        self.assertEqual(original['dependencyPreparationVersion'], 1)
        context: dict[str, Any] = dict(schemaVersion=1, evidenceRole='layoutOnly', passed=False, observationAttempted=False,
            observationSeconds=0, inputEvidenceVersion=1, dependencyPreparationVersion=1,
            inputEvidenceFailures=[], checkpoints=[], failure=dict(stage='context', code='operationFailed'))
        for result in (original, context):
            self.assertIs(layout.validate_layout_result(result, self.manifest), result)
            for replacement in (None, True, False, 0, 2, 1.0, '1', [], {}):
                with self.subTest(context=result is context, replacement=replacement), self.assertRaises(layout.Refused):
                    layout.validate_layout_result(dict(result, dependencyPreparationVersion=replacement), self.manifest)
            for fields in (['dependencyPreparationVersion'], ['dependencyPreparationVersion', 'inputEvidenceVersion'],
                    ['dependencyPreparationVersion', 'inputEvidenceVersion', 'inputEvidenceFailures']):
                value = deepcopy(result)
                for field in fields:
                    value.pop(field)
                if len(fields) == 3:
                    for checkpoint in value['checkpoints']:
                        checkpoint.pop('inputEvidence', None)
                with self.subTest(fields=fields), self.assertRaises(layout.Refused):
                    layout.validate_layout_result(value, self.manifest)
            for field in ('dependencyPreparation', 'environment', 'argv', 'pubOutput'):
                with self.subTest(field=field), self.assertRaises(layout.Refused):
                    layout.validate_layout_result(dict(result, **{field: 'private text'}), self.manifest)
        target = Path(self.temp.name) / 'downgraded/layout.json'
        value = dict(original, dependencyPreparationVersion=True)
        with self.assertRaises(layout.Refused):
            layout.write_exclusive(target, value)
        self.assertFalse(target.parent.exists())

    def test_main_context_failure_includes_preparation_marker_without_launch(self):
        root = Path(self.temp.name) / 'main'
        root.mkdir()
        with patch.object(sys, 'argv', ['verify_diagnostic_layout.py', 'run']), \
             patch.dict(layout.os.environ, RUNNER_TEMP=str(root), GITHUB_EVENT_PATH=str(root / 'missing.json')), \
             patch.object(layout, 'select_phase') as select, patch.object(layout, 'WindowsJob') as job:
            code = layout.main()
        result = layout.strict_json((root / 'diagnostic-layout-evidence/layout.json').read_bytes())
        self.assertEqual(code, 1)
        self.assertEqual(result['dependencyPreparationVersion'], 1)
        self.assertEqual(result['failure'], dict(stage='context', code='operationFailed'))
        self.assertEqual(result['checkpoints'], [])
        self.assertFalse(result['observationAttempted'])
        select.assert_not_called()
        job.assert_not_called()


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

    def test_optional_environment_reaches_popen_before_job_assignment_and_resume(self):
        for environment in (None, dict(os.environ, FLUTTER_ROOT='synthetic sdk')):
            with self.subTest(explicit=environment is not None), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                job = layout.WindowsJob.__new__(layout.WindowsJob)
                job.kernel = Mock()
                job.kernel.CreateJobObjectW.return_value = 123
                job.kernel.CloseHandle.return_value = True
                events = []
                process = Mock(pid=456, _handle=789)
                process.wait.return_value = 0
                def launch(*args, **kwargs):
                    events.append('createSuspended')
                    self.assertIs(kwargs['env'], environment)
                    self.assertEqual(kwargs['creationflags'], 0x00000004 | 0x08000000)
                    return process
                job.kernel.AssignProcessToJobObject.side_effect = lambda *args: events.append('assign') or True
                with patch.object(job, 'kill_on_close'), \
                     patch.object(job, 'resume', side_effect=lambda pid: events.append('resume')), \
                     patch.object(job, 'process_handles', return_value=[]), patch.object(job, 'active', return_value=0), \
                     patch.object(job, 'drain'), patch.object(layout.subprocess, 'Popen', side_effect=launch):
                    if environment is None:
                        result = job.run(['fixture'], root, root / 'child.log', 10)
                    else:
                        result = job.run(['fixture'], root, root / 'child.log', 10, env=environment)
                self.assertEqual(events, ['createSuspended', 'assign', 'resume'])
                self.assertEqual(result['exitCode'], 0)
                self.assertTrue(result['cleaned'])
                job.kernel.CloseHandle.assert_called_once_with(123)

    def test_environment_launch_exception_still_closes_job_without_mutating_mapping(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            job = layout.WindowsJob.__new__(layout.WindowsJob)
            job.kernel = Mock()
            job.kernel.CreateJobObjectW.return_value = 123
            job.kernel.CloseHandle.return_value = True
            environment = dict(os.environ, FLUTTER_ROOT='synthetic sdk')
            original = dict(environment)
            with patch.object(job, 'kill_on_close'), \
                 patch.object(layout.subprocess, 'Popen', side_effect=OSError('synthetic launch failure')), \
                 self.assertRaises(OSError):
                job.run(['fixture'], root, root / 'child.log', 10, env=environment)
            self.assertEqual(environment, original)
            job.kernel.AssignProcessToJobObject.assert_not_called()
            job.kernel.CloseHandle.assert_called_once_with(123)

    @unittest.skipUnless(os.name == 'nt', 'Windows process containment requires Windows')
    def test_real_environment_child_keeps_inheritance_exit_and_descendant_cleanup(self):
        with tempfile.TemporaryDirectory() as temp, patch.dict(os.environ,
                FLUTTER_ROOT='synthetic parent root', QA_LAYOUT_INHERITED_SENTINEL='retained'):
            root = Path(temp)
            sdk = root / 'verified sdk'
            script = root / 'environment.py'
            script.write_text('import os, subprocess, sys\n'
                'assert os.environ["FLUTTER_ROOT"] == sys.argv[1]\n'
                'assert os.environ["QA_LAYOUT_INHERITED_SENTINEL"] == "retained"\n'
                'assert os.environ.get("SYSTEMROOT") or os.environ.get("SystemRoot")\n'
                'subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"])\n'
                'print("environment verified", flush=True)\n'
                'sys.exit(int(sys.argv[2]))\n', encoding='utf-8')
            parent = dict(os.environ)
            environment = layout.pub_environment(sdk)
            self.assertEqual(dict(os.environ), parent)
            for exit_code in (0, 17):
                job = layout.WindowsJob()
                with self.subTest(exitCode=exit_code), patch.object(job.kernel, 'CloseHandle', wraps=job.kernel.CloseHandle) as close:
                    log = root / ('child-' + str(exit_code) + '.log')
                    result = job.run([sys.executable, str(script), str(sdk.resolve()), str(exit_code)], root, log, 10, env=environment)
                self.assertEqual(result['exitCode'], exit_code)
                self.assertTrue(result['cleaned'])
                self.assertGreaterEqual(close.call_count, 2)
                self.assertEqual(log.read_bytes().strip(), b'environment verified')
                self.assertEqual(dict(os.environ), parent)

    @unittest.skipUnless(os.name == 'nt', 'Windows process containment requires Windows')
    def test_real_environment_timeout_retains_124_and_parent_after_cleanup(self):
        with tempfile.TemporaryDirectory() as temp, patch.dict(os.environ,
                FLUTTER_ROOT='synthetic parent root', QA_LAYOUT_INHERITED_SENTINEL='retained'):
            root = Path(temp)
            sdk = root / 'verified sdk'
            script = root / 'environment_timeout.py'
            script.write_text('import os, sys, time\n'
                'assert os.environ["FLUTTER_ROOT"] == sys.argv[1]\n'
                'assert os.environ["QA_LAYOUT_INHERITED_SENTINEL"] == "retained"\n'
                'print("environment verified", flush=True)\ntime.sleep(60)\n', encoding='utf-8')
            parent = dict(os.environ)
            log = root / 'timeout.log'
            result = layout.WindowsJob().run([sys.executable, str(script), str(sdk.resolve())],
                root, log, 1, env=layout.pub_environment(sdk))
            self.assertEqual(result['exitCode'], 124)
            self.assertTrue(result['cleaned'])
            self.assertEqual(log.read_bytes().strip(), b'environment verified')
            self.assertEqual(dict(os.environ), parent)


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
