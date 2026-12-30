"""Retain only validated playback JSON and report incomplete native observations."""
import argparse
import hashlib
import json
from pathlib import Path
import re

from build_identity import FIELDS, decode_identity, require_candidate, unique_fields, validate_identity


PREFIX = 'PLAYBACK_EVIDENCE '
SUITES = {'localPlayback', 'relayPlayback', 'streamPlayback'}
ROLES = {'debugIntegration', 'releaseCandidate', 'localUnit'}
SCENARIOS = {'local', 'blender', 'hongguo', 'relay'}
ACTIONS = {
    'start', 'switchEpisode', 'resume', 'remount', 'retryLookup', 'detail',
    'detailRetry', 'pause', 'seek', 'checkpoint', 'unmount', 'returnToResults',
}
OUTCOMES = {'passed', 'failed', 'unavailable', 'incomplete'}
FAILURES = {
    'none', 'assertion', 'nativeError', 'clockThreshold', 'firstReading',
    'checkpoint', 'generationChanged', 'episodeChanged', 'identityMismatch',
    'capacity', 'navigation',
}
STAGES = {
    'release', 'resolve', 'relay', 'read', 'file', 'open', 'initialize',
    'restore', 'progress', 'play', 'pause', 'seek', 'stall', 'callback',
}
COMMON = {'schemaVersion', 'record', 'suite', 'session', 'elapsedUs'}
ATTEMPT_FIELDS = {
    'testAttempt', 'parentAttempt', 'candidate', 'scenario', 'action', 'checkpointSeconds',
}
SNAPSHOT_FIELDS = {
    'elapsedUs', 'clock', 'player', 'backend', 'attempt', 'generation',
    'positionMs', 'buffering', 'playing', 'initialized', 'hasError',
    'loading', 'foreground', 'seekPending', 'phase',
}
SUMMARY_FIELDS = {
    'attempt', 'parentAttempt', 'player', 'backend', 'generation', 'origin', 'action',
    'startedElapsedUs', 'endedElapsedUs', 'resumed', 'clockAdvanced', 'outcome',
    'stage', 'triggerStage', 'failureKind', 'readFailure',
}
ANSI = re.compile(r'\x1b\[[0-?]*[ -/]*[@-~]')


def fields(value, expected):
    if not isinstance(value, dict) or set(value) != set(expected):
        raise ValueError('fields')


def integer(value, *, nullable=False, positive=False, signed=False):
    if nullable and value is None:
        return
    minimum = -(2 ** 63) if signed else 1 if positive else 0
    if type(value) is not int or not minimum <= value <= 2 ** 63 - 1:
        raise ValueError('integer')


def boolean(value, *, nullable=False):
    if not (nullable and value is None) and type(value) is not bool:
        raise ValueError('boolean')


def enum(value, allowed, *, nullable=False):
    if not (nullable and value is None) and (not isinstance(value, str) or value not in allowed):
        raise ValueError('enum')


def snapshot(value, *, sample=False):
    expected = SNAPSHOT_FIELDS - {'elapsedUs'} | {'playbackElapsedUs'} if sample else SNAPSHOT_FIELDS
    fields(value, expected)
    integer(value['playbackElapsedUs' if sample else 'elapsedUs'])
    enum(value['clock'], {'monotonic', 'injected'})
    integer(value['player'], positive=True)
    integer(value['backend'], nullable=True, positive=True)
    integer(value['attempt'])
    integer(value['generation'])
    integer(value['positionMs'], nullable=True, signed=True)
    for key in ('buffering', 'playing', 'initialized', 'hasError'):
        boolean(value[key], nullable=True)
    for key in ('loading', 'foreground', 'seekPending'):
        boolean(value[key])
    enum(value['phase'], {'idle', 'loading', 'playing', 'paused', 'failed'})


def product_sample(value):
    fields(value, SNAPSHOT_FIELDS | {'seq', 'trigger'})
    integer(value['seq'], positive=True)
    enum(value['trigger'], {'callback', 'poll', 'watchdog', 'command', 'failure'})
    snapshot({key: value[key] for key in SNAPSHOT_FIELDS})


def attempt_summary(value):
    fields(value, SUMMARY_FIELDS)
    for key in ('attempt', 'player'):
        integer(value[key], positive=True)
    for key in ('parentAttempt', 'backend'):
        integer(value[key], nullable=True, positive=True)
    integer(value['generation'])
    integer(value['startedElapsedUs'])
    integer(value['endedElapsedUs'], nullable=True)
    enum(value['origin'], {'asset', 'download', 'hongguo', 'blender', 'online'})
    enum(value['action'], {'start', 'resume', 'restart', 'retry'})
    enum(value['outcome'], {'loading', 'ready', 'observedProgress', 'failed', 'cancelled', 'closed'})
    for key in ('resumed', 'clockAdvanced'):
        boolean(value[key])
    for key in ('stage', 'triggerStage'):
        enum(value[key], STAGES, nullable=True)
    enum(value['failureKind'], {
        'timeout', 'connection', 'response', 'noPreview', 'invalid', 'missing', 'file', 'unknown',
    }, nullable=True)
    enum(value['readFailure'], {'timeout', 'interrupted'}, nullable=True)


def bounded_list(value, maximum, validate):
    if not isinstance(value, list) or len(value) > maximum:
        raise ValueError('capacity')
    for item in value:
        validate(item)


def report(value):
    fields(value, {'schemaVersion', 'samples', 'attempts', 'samplesTruncated',
                   'attemptsTruncated', 'firstFailure'})
    if type(value['schemaVersion']) is not int or value['schemaVersion'] != 1:
        raise ValueError('schema')
    bounded_list(value['samples'], 64, product_sample)
    bounded_list(value['attempts'], 16, attempt_summary)
    integer(value['samplesTruncated'])
    integer(value['attemptsTruncated'])
    if value['firstFailure'] is not None:
        first = value['firstFailure']
        fields(first, {'attempt', 'samples', 'samplesTruncated'})
        attempt_summary(first['attempt'])
        bounded_list(first['samples'], 64, product_sample)
        integer(first['samplesTruncated'])


def attempt(value, *, nullable=False):
    for key in ('testAttempt', 'parentAttempt'):
        integer(value[key], nullable=nullable or key == 'parentAttempt', positive=True)
    integer(value['candidate'], nullable=True, positive=True)
    if value['candidate'] is not None and value['candidate'] > 5:
        raise ValueError('candidate')
    integer(value['checkpointSeconds'], nullable=True)
    enum(value['scenario'], SCENARIOS, nullable=nullable)
    enum(value['action'], ACTIONS, nullable=nullable)


def validate_record(value):
    if not isinstance(value, dict):
        raise ValueError('record')
    if type(value.get('schemaVersion')) is not int or value['schemaVersion'] != 1:
        raise ValueError('schema')
    enum(value.get('suite'), SUITES)
    integer(value.get('session'), positive=True)
    integer(value.get('elapsedUs'))
    record = value.get('record')
    if record == 'header':
        fields(value, COMMON | {'role', 'identity', 'candidateMatched', 'clock'})
        enum(value['role'], ROLES)
        boolean(value['candidateMatched'])
        enum(value['clock'], {'monotonic'})
        identity = value['identity']
        if isinstance(identity, dict) and identity.get('kind') == 'unknown':
            fields(identity, FIELDS)
            if type(identity['schemaVersion']) is not int or identity['schemaVersion'] != 1 or any(
                identity[key] is not None for key in FIELDS if key not in ('schemaVersion', 'kind')
            ):
                raise ValueError('identity')
        else:
            validate_identity(identity)
    elif record == 'windowStart':
        fields(value, COMMON | ATTEMPT_FIELDS | {'window', 'kind'})
        attempt(value)
        integer(value['window'], positive=True)
        enum(value['kind'], {'advance', 'resumeAdvance', 'firstReading', 'pause'})
    elif record == 'sample':
        extra = {'seq', 'window', 'testAttempt', 'playbackElapsedUs'} | SNAPSHOT_FIELDS - {'elapsedUs'}
        fields(value, COMMON | extra)
        for key in ('seq', 'window', 'testAttempt'):
            integer(value[key], positive=True)
        snapshot({key: value[key] for key in extra - {'seq', 'window', 'testAttempt'}}, sample=True)
    elif record == 'windowEnd':
        fields(value, COMMON | {'window', 'testAttempt', 'outcome', 'failure',
                                'samples', 'truncated', 'complete'})
        integer(value['window'], positive=True)
        integer(value['testAttempt'], positive=True)
        enum(value['outcome'], OUTCOMES)
        enum(value['failure'], FAILURES)
        integer(value['samples'])
        integer(value['truncated'])
        boolean(value['complete'])
        if value['samples'] > 128:
            raise ValueError('capacity')
    elif record == 'action':
        fields(value, COMMON | ATTEMPT_FIELDS | {'event', 'outcome', 'snapshot', 'evidence'})
        enum(value['event'], {'attemptStart', 'observation', 'attemptEnd', 'failure'})
        attempt(value, nullable=value['event'] == 'failure')
        enum(value['outcome'], OUTCOMES, nullable=True)
        if value['snapshot'] is not None:
            snapshot(value['snapshot'])
        if value['evidence'] is not None:
            report(value['evidence'])
    elif record == 'sessionEnd':
        fields(value, COMMON | {'outcome', 'complete', 'windows', 'samples', 'attempts'})
        enum(value['outcome'], OUTCOMES)
        boolean(value['complete'])
        for key in ('windows', 'samples', 'attempts'):
            integer(value[key])
    else:
        raise ValueError('record')
    return value


def extract(lines, *, commit=None, run=None, run_attempt=None, role='debugIntegration', expected_identity=None):
    records = []
    sessions = {}
    rejected = 0
    for line in lines:
        location = line.find(PREFIX)
        if location < 0:
            continue
        try:
            payload = ANSI.sub('', line[location + len(PREFIX):]).strip()
            if len(payload) > 262144 or len(records) >= 200000:
                raise ValueError('capacity')
            value = validate_record(json.loads(payload, object_pairs_hook=unique_fields))
        except (ValueError, TypeError, KeyError):
            rejected += 1
            continue
        records.append(value)
        key = (value['suite'], value['session'])
        state = sessions.setdefault(key, {
            'header': None, 'end': None, 'windows': {}, 'attempts': {},
            'sequences': [], 'observations': 0, 'invalid': False, 'failed': False,
        })
        if state['end'] is not None:
            state['invalid'] = True
        record = value['record']
        if record == 'header':
            if state['header'] is not None:
                state['invalid'] = True
            state['header'] = value
            try:
                if value['role'] != role:
                    raise ValueError('role')
                if any(item is not None for item in (commit, run, run_attempt)):
                    require_candidate(value['identity'], commit=commit, run=run, run_attempt=run_attempt)
                    if value['candidateMatched'] is not True:
                        raise ValueError('candidate')
                if expected_identity is not None and value['identity'] != expected_identity:
                    raise ValueError('identity')
            except ValueError:
                state['invalid'] = True
        elif state['header'] is None:
            state['invalid'] = True
        if record == 'windowStart':
            window = value['window']
            if window in state['windows']:
                state['invalid'] = True
            state['windows'][window] = {'start': value, 'end': None, 'samples': []}
        elif record == 'sample':
            window = state['windows'].get(value['window'])
            if window is None or window['end'] is not None:
                state['invalid'] = True
            else:
                window['samples'].append(value)
                state['sequences'].append(value['seq'])
                if (value['clock'] != 'monotonic' or
                        value['testAttempt'] != window['start']['testAttempt']):
                    state['invalid'] = True
        elif record == 'windowEnd':
            window = state['windows'].get(value['window'])
            if window is None or window['end'] is not None:
                state['invalid'] = True
            else:
                window['end'] = value
                if value['testAttempt'] != window['start']['testAttempt']:
                    state['invalid'] = True
            state['failed'] |= value['outcome'] == 'failed'
        elif record == 'action':
            event = value['event']
            if event == 'attemptStart':
                if value['testAttempt'] in state['attempts']:
                    state['invalid'] = True
                state['attempts'][value['testAttempt']] = False
            elif event == 'attemptEnd':
                if state['attempts'].get(value['testAttempt']) is not False:
                    state['invalid'] = True
                state['attempts'][value['testAttempt']] = True
            if value['snapshot'] is not None:
                state['observations'] += 1
                if value['snapshot']['clock'] != 'monotonic':
                    state['invalid'] = True
            state['failed'] |= value['outcome'] == 'failed'
        elif record == 'sessionEnd':
            state['end'] = value
            state['failed'] |= value['outcome'] == 'failed'
    summaries = []
    for (suite, session), state in sessions.items():
        complete = state['header'] is not None and state['end'] is not None and not state['invalid']
        windows = state['windows']
        for window in windows.values():
            end = window['end']
            samples = window['samples']
            times = [value['elapsedUs'] for value in samples]
            complete &= (end is not None and bool(samples) and len(samples) <= 128
                         and end['samples'] == len(samples) and end['complete']
                         and end['truncated'] == 0 and end['outcome'] != 'incomplete'
                         and times == sorted(times))
        sequences = state['sequences']
        complete &= sequences == list(range(1, len(sequences) + 1))
        complete &= bool(sequences or state['observations'])
        complete &= bool(state['attempts']) and all(state['attempts'].values())
        if state['end'] is not None:
            end = state['end']
            complete &= (end['complete'] and end['outcome'] != 'incomplete'
                         and end['windows'] == len(windows) and end['samples'] == len(sequences)
                         and end['attempts'] == len(state['attempts']))
        summaries.append({
            'suite': suite, 'session': session, 'complete': bool(complete),
            'outcome': state['end']['outcome'] if complete else 'incomplete',
            'hasFailure': state['failed'], 'windows': len(windows),
            'samples': len(sequences), 'attempts': len(state['attempts']),
        })
    complete = bool(summaries) and rejected == 0 and all(item['complete'] for item in summaries)
    summary = {
        'schemaVersion': 1, 'evidenceRole': role, 'records': len(records),
        'rejectedRecords': rejected, 'complete': complete, 'sessions': summaries,
        'passed': complete and all(item['outcome'] == 'passed' and not item['hasFailure'] for item in summaries),
    }
    return records, summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--input', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--summary', required=True, type=Path)
    parser.add_argument('--binary', required=True, type=Path)
    parser.add_argument('--identity-asset', required=True, type=Path)
    parser.add_argument('--commit', required=True)
    parser.add_argument('--run', required=True)
    parser.add_argument('--run-attempt', required=True)
    parser.add_argument('--role', choices=sorted(ROLES), default='debugIntegration')
    args = parser.parse_args()
    expected = None
    identity_valid = False
    try:
        expected = decode_identity(args.identity_asset.read_bytes(), require_ci=True)
        require_candidate(expected, commit=args.commit, run=args.run, run_attempt=args.run_attempt)
        identity_valid = True
    except (OSError, ValueError):
        pass
    if args.input.is_file():
        with args.input.open(encoding='utf-8-sig', errors='replace') as stream:
            records, summary = extract(
                stream, commit=args.commit, run=args.run, run_attempt=args.run_attempt,
                role=args.role, expected_identity=expected,
            )
    else:
        records, summary = extract([])
    summary['expectedIdentityValid'] = identity_valid
    summary['binaryPresent'] = args.binary.is_file()
    summary['binarySha256'] = hashlib.sha256(args.binary.read_bytes()).hexdigest() if args.binary.is_file() else None
    summary['complete'] &= identity_valid and summary['binaryPresent']
    summary['passed'] &= summary['complete']
    for target in (args.output, args.summary):
        target.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(b''.join(
        (json.dumps(value, ensure_ascii=True, separators=(',', ':')) + '\n').encode('utf-8')
        for value in records
    ))
    args.summary.write_bytes((json.dumps(summary, indent=2) + '\n').encode('utf-8'))
    print(json.dumps(summary, indent=2))
    return 0 if summary['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
