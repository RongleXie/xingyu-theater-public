import contextlib
import copy
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tool'))
from build_identity import encode_identity
from extract_playback_evidence import PREFIX, extract, main


IDENTITY = {
    'schemaVersion': 1, 'kind': 'ci', 'appVersion': '1.0.0+1',
    'commit': 'a' * 40, 'run': '42', 'runAttempt': '2',
    'flutterVersion': '3.50.3', 'frameworkRevision': 'b' * 40,
    'dartVersion': '3.13.0', 'pubspecLockSha256': 'c' * 64, 'sourceTreeSha256': 'd' * 64,
}
SNAPSHOT = {
    'elapsedUs': 100, 'clock': 'monotonic', 'player': 1, 'backend': 1,
    'attempt': 1, 'generation': 1, 'positionMs': 4000, 'buffering': False,
    'playing': True, 'initialized': True, 'hasError': False,
    'loading': False, 'foreground': True, 'seekPending': False, 'phase': 'playing',
}
ATTEMPT = {
    'testAttempt': 1, 'parentAttempt': None, 'candidate': 1,
    'scenario': 'hongguo', 'action': 'resume', 'checkpointSeconds': 4,
}


def record(record_kind, **values):
    return {
        'schemaVersion': 1, 'record': record_kind, 'suite': 'streamPlayback',
        'session': 1, 'elapsedUs': 1000, **values,
    }


def product_report():
    attempt = {
        'attempt': 1, 'parentAttempt': None, 'player': 1, 'backend': 1,
        'generation': 1, 'origin': 'hongguo', 'action': 'resume',
        'startedElapsedUs': 1, 'endedElapsedUs': 100, 'resumed': True,
        'clockAdvanced': False, 'outcome': 'failed', 'stage': 'stall',
        'triggerStage': 'stall', 'failureKind': 'timeout', 'readFailure': None,
    }
    sample = {**SNAPSHOT, 'seq': 1, 'trigger': 'failure'}
    return {
        'schemaVersion': 1, 'samples': [sample], 'attempts': [attempt],
        'samplesTruncated': 2, 'attemptsTruncated': 0,
        'firstFailure': {'attempt': attempt, 'samples': [sample], 'samplesTruncated': 2},
    }


def records():
    return [
        record('header', role='debugIntegration', identity=IDENTITY,
               candidateMatched=True, clock='monotonic'),
        record('action', **ATTEMPT, event='attemptStart', outcome=None, snapshot=None, evidence=None),
        record('windowStart', **ATTEMPT, window=1, kind='resumeAdvance'),
        *[record('sample', **{key: value for key, value in SNAPSHOT.items() if key != 'elapsedUs'},
                 seq=index + 1, window=1, testAttempt=1,
                 playbackElapsedUs=100 + index * 200000, elapsedUs=1000 + index * 200000,
                 ) for index in range(3)],
        record('windowEnd', window=1, testAttempt=1, outcome='passed', failure='none',
               samples=3, truncated=0, complete=True),
        record('action', **ATTEMPT, event='attemptEnd', outcome='passed', snapshot=SNAPSHOT, evidence=None),
        record('sessionEnd', outcome='passed', complete=True, windows=1, samples=3, attempts=1),
    ]


def lines(values):
    return ['verbose title URL https://private.invalid/password=secret\n',
            *['[ +20 ms] ' + PREFIX + json.dumps(value) + '\n' for value in values]]


def candidate_extract(values):
    return extract(lines(values), commit='a' * 40, run='42', run_attempt='2', expected_identity=IDENTITY)


class PlaybackEvidenceExtractorTests(unittest.TestCase):
    def test_complete_records_survive_with_real_times_repeated_positions_and_no_verbose(self):
        output, summary = candidate_extract(records())
        self.assertTrue(summary['complete'])
        self.assertTrue(summary['passed'])
        self.assertEqual(summary['records'], 9)
        self.assertEqual(summary['sessions'][0]['samples'], 3)
        self.assertEqual([value['positionMs'] for value in output if value['record'] == 'sample'], [4000] * 3)
        self.assertNotIn('private.invalid', json.dumps(output))
        # Extraction records the evidence. The unchanged native test owns the
        # clock threshold, so repeated raw values are retained as received.

    def test_first_failure_and_later_success_remain_separate(self):
        first = records()
        first[-3].update(outcome='failed', failure='clockThreshold')
        first[-2].update(outcome='failed', evidence=product_report())
        first[-1]['outcome'] = 'failed'
        later = copy.deepcopy(records())
        for value in later:
            value['session'] = 2
        output, summary = candidate_extract(first + later)
        self.assertTrue(summary['complete'])
        self.assertFalse(summary['passed'])
        self.assertEqual([item['outcome'] for item in summary['sessions']], ['failed', 'passed'])
        self.assertEqual(output[-11]['record'], 'action')
        self.assertTrue(any(value.get('evidence') for value in output))

    def test_expanded_reporter_and_ansi_preserve_long_json_records(self):
        values = copy.deepcopy(records())
        values[-3].update(outcome='failed', failure='clockThreshold')
        values[-2].update(outcome='failed', evidence=product_report())
        evidence = values[-2]['evidence']
        evidence['samples'] = [
            {**evidence['samples'][0], 'seq': index + 1}
            for index in range(64)
        ]
        values[-1]['outcome'] = 'failed'
        reporter_lines = [
            '\x1b[36m00:01 +1: \x1b[0m' + PREFIX + json.dumps(value) + '\x1b[0m\r\n'
            for value in values
        ]
        self.assertGreater(max(map(len, reporter_lines)), 1024)
        output, summary = extract(
            ['verbose https://private.invalid/password=secret\n', *reporter_lines],
            commit='a' * 40, run='42', run_attempt='2', expected_identity=IDENTITY,
        )
        self.assertEqual(output, values)
        self.assertTrue(summary['complete'])
        self.assertFalse(summary['passed'])
        self.assertEqual(summary['rejectedRecords'], 0)
        self.assertNotIn('private.invalid', json.dumps(output))

    def test_wrapped_or_truncated_records_remain_rejected(self):
        valid = lines(records())
        header = valid[1]
        middle = header.index('identity')
        for broken in ([header[:middle] + '\n', header[middle:]], [header[:middle]]):
            with self.subTest(broken=broken):
                output, summary = extract([*broken, *valid[2:]])
                self.assertEqual(summary['rejectedRecords'], 1)
                self.assertFalse(summary['complete'])
                self.assertFalse(summary['passed'])
                self.assertFalse(any(value['record'] == 'header' for value in output))

    def test_missing_end_records_and_sample_counts_are_incomplete(self):
        for kind in ('header', 'windowEnd', 'sessionEnd'):
            with self.subTest(kind=kind):
                _, summary = candidate_extract([item for item in records() if item['record'] != kind])
                self.assertFalse(summary['complete'])
                self.assertFalse(summary['passed'])
        for index, key, value in ((6, 'samples', 4), (6, 'truncated', 1),
                                  (8, 'complete', False), (8, 'windows', 2), (8, 'attempts', 2)):
            values = records()
            values[index][key] = value
            with self.subTest(index=index, key=key):
                self.assertFalse(candidate_extract(values)[1]['complete'])
        self.assertFalse(candidate_extract([])[1]['complete'])

    def test_candidate_role_commit_run_attempt_and_identity_must_match(self):
        for field, value in (('commit', 'e' * 40), ('run', '43'), ('runAttempt', '3'),
                             ('flutterVersion', '3.50.4'), ('sourceTreeSha256', 'e' * 64)):
            values = copy.deepcopy(records())
            values[0]['identity'][field] = value
            with self.subTest(field=field):
                self.assertFalse(candidate_extract(values)[1]['complete'])
        for field, value in [('role', 'releaseCandidate'), ('candidateMatched', False)]:
            values = records()
            values[0][field] = value
            self.assertFalse(candidate_extract(values)[1]['complete'])

    def test_local_and_unknown_headers_are_explicit_and_cannot_pass_ci(self):
        for kind in ('local', 'unknown'):
            values = copy.deepcopy(records())
            values[0]['identity'] = {
                key: value if key == 'schemaVersion' or (kind == 'local' and key == 'appVersion')
                else kind if key == 'kind' else None for key, value in IDENTITY.items()
            }
            values[0]['candidateMatched'] = False
            self.assertTrue(extract(lines(values))[1]['complete'])
            self.assertFalse(candidate_extract(values)[1]['complete'])

    def test_schema_drops_unsafe_data_at_every_nested_boundary(self):
        secrets = ['https://private.invalid/video', 'private.invalid', 'C:/private/file',
                   '剧目敏感标题', 'hg-999-1', 'Authorization: Bearer secret', 'password=secret']
        for secret in secrets:
            for location in ('top', 'snapshot', 'identity', 'report', 'firstFailure', 'attempt', 'sample'):
                values = copy.deepcopy(records())
                values[-2]['evidence'] = product_report()
                target = {
                    'top': values[-2], 'snapshot': values[-2]['snapshot'], 'identity': values[0]['identity'],
                    'report': values[-2]['evidence'], 'firstFailure': values[-2]['evidence']['firstFailure'],
                    'attempt': values[-2]['evidence']['attempts'][0],
                    'sample': values[-2]['evidence']['samples'][0],
                }[location]
                target['privateText'] = secret
                output, summary = candidate_extract(values)
                with self.subTest(location=location, secret=secret):
                    self.assertEqual(summary['rejectedRecords'], 1)
                    self.assertFalse(summary['complete'])
                    self.assertNotIn(secret, json.dumps(output, ensure_ascii=False))

    def test_unknown_enum_and_capacity_overflow_fail_without_echoing_invalid_payload(self):
        values = records()
        values[3]['phase'] = 'https://private.invalid'
        output, summary = candidate_extract(values)
        self.assertEqual(summary['rejectedRecords'], 1)
        self.assertNotIn('private.invalid', json.dumps(output))
        values = records()
        values[-2]['evidence'] = product_report()
        values[-2]['evidence']['samples'] *= 65
        self.assertEqual(candidate_extract(values)[1]['rejectedRecords'], 1)
        output, summary = extract([PREFIX + '{bad JSON', PREFIX + 'x' * 262145])
        self.assertEqual(output, [])
        self.assertEqual(summary['rejectedRecords'], 2)
        duplicate = json.dumps(records()[-1]).replace(
            '"outcome": "passed"', '"outcome": "failed", "outcome": "passed"',
        )
        self.assertEqual(extract([PREFIX + duplicate])[1]['rejectedRecords'], 1)

    def test_raw_snapshot_nulls_and_unavailable_window_are_preserved(self):
        values = records()
        for key in ('positionMs', 'buffering', 'playing', 'initialized', 'hasError'):
            values[3][key] = None
        values[6]['outcome'] = 'unavailable'
        self.assertTrue(candidate_extract(values)[1]['complete'])

    def test_repeated_sequences_injected_clock_and_missing_attempt_end_are_incomplete(self):
        for change in ('sequence', 'clock', 'attempt'):
            values = records()
            if change == 'sequence':
                values[4]['seq'] = 1
            elif change == 'clock':
                values[4]['clock'] = 'injected'
            else:
                values.pop(-2)
            self.assertFalse(candidate_extract(values)[1]['complete'])

    def test_cli_writes_safe_outputs_on_missing_or_partial_input_and_hashes_debug_binary(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            log = root / 'native.log'
            output = root / 'evidence.jsonl'
            summary = root / 'summary.json'
            binary = root / 'debug.exe'
            binary.write_bytes(b'Debug integration binary')
            identity_asset = root / 'identity.json'
            identity_asset.write_bytes(encode_identity(IDENTITY))
            arguments = [
                'extract', '--input', str(log), '--output', str(output), '--summary', str(summary),
                '--binary', str(binary), '--identity-asset', str(identity_asset),
                '--commit', 'a' * 40, '--run', '42', '--run-attempt', '2',
            ]
            with patch.object(sys, 'argv', arguments), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(main(), 1)
                self.assertTrue(output.is_file())
                self.assertFalse(json.loads(summary.read_text())['complete'])
                log.write_text('', encoding='utf-8')
                self.assertEqual(main(), 1)
                empty_report = json.loads(summary.read_text())
                self.assertEqual(empty_report['records'], 0)
                self.assertEqual(empty_report['rejectedRecords'], 0)
                self.assertTrue(empty_report['expectedIdentityValid'])
                self.assertTrue(empty_report['binaryPresent'])
                self.assertFalse(empty_report['complete'])
                self.assertFalse(empty_report['passed'])
                self.assertEqual(output.read_bytes(), b'')
                log.write_text(''.join(lines(records())), encoding='utf-8')
                self.assertEqual(main(), 0)
            report = json.loads(summary.read_text())
            self.assertEqual(report['evidenceRole'], 'debugIntegration')
            self.assertEqual(len(report['binarySha256']), 64)
            self.assertNotIn('Debug integration binary', output.read_text())
            self.assertNotIn('private.invalid', output.read_text())


if __name__ == '__main__':
    unittest.main()
