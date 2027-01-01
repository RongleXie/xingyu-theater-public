"""Run the pinned layout preflight without launching the release candidate."""
from __future__ import annotations

import argparse
import base64
import ctypes as c
from ctypes import wintypes as w
import hashlib
import importlib.util
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
from types import SimpleNamespace
from typing import Any, Mapping

ROOT = Path(__file__).resolve().parents[2]
RESERVED = 'app/test/qa_diagnostic_navigation_test.dart'
HARNESS = 'qa/layout/diagnostic_navigation_test.dart'
OBSERVATION_MESSAGE = 'test: observe original V6 candidate'
OBSERVATION_ENABLED = False  # P1 deliberately has no native execution branch.
REPOSITORY = 'RongleXie/xingyu-theater-public'
REPOSITORY_ID = 1498903163
REF = 'refs/heads/qa/v6-foreground-12-31'
CASES = ('primaryShort', 'longDiagnostic', 'storageNotice', 'textScale112',
         'smallReachability', 'largeReachability', 'noticeRemoved')
GENERATED = ('app/.dart_tool', 'app/build', 'app/.flutter-plugins-dependencies',
             'app/.packages', 'app/windows/flutter/ephemeral',
             'app/linux/flutter/ephemeral', 'app/macos/Flutter/ephemeral')
STAGES = ('home', 'noticeRemoved', 'settingsTarget', 'settingsOpened', 'trackTarget',
          'trackScrolled', 'diagnosticTarget', 'dialogOpened', 'textTarget',
          'textFocused', 'selected', 'copied', 'barrierTarget', 'dialogClosed',
          'returnTarget', 'homeRestored')
PRIMARY_STAGES = tuple(s for s in STAGES if s != 'noticeRemoved')
KEYBOARD_STAGES = ('home', 'settingsOpened', 'dialogOpened', 'textFocused',
                   'selected', 'copied', 'dialogClosed', 'homeRestored')


class Refused(RuntimeError):
    pass


def require(condition: Any, code: str) -> None:
    if not condition:
        raise Refused(code)


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def file_sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def strict_json(data: str | bytes) -> Any:
    def pairs(items: list[tuple[str, Any]]) -> dict[str, Any]:
        result: dict[str, Any] = {}
        for key, value in items:
            require(key not in result, 'duplicateJsonKey')
            result[key] = value
        return result
    return json.loads(data, object_pairs_hook=pairs,
                      parse_constant=lambda _: (_ for _ in ()).throw(Refused('nonfiniteJson')))


def git(root: Path, *args: str) -> bytes:
    return subprocess.run(['git', '-C', str(root), *args], check=True,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=90).stdout


def repository_root(root: Path) -> None:
    require(Path(git(root, 'rev-parse', '--show-toplevel').decode().strip()).resolve()
            == root.resolve(), 'nestedRepositoryMismatch')


def commit_message(root: Path, revision: str) -> str:
    raw = git(root, 'cat-file', 'commit', revision).split(b'\n\n', 1)
    require(len(raw) == 2, 'invalidGitCommit')
    message = raw[1]
    # Remove exactly the conventional final LF. Preserve extra lines and spaces.
    if message.endswith(b'\n'):
        message = message[:-1]
    return message.decode('utf-8', errors='strict')


def select_phase(root: Path, payload: Any, env: Mapping[str, str]) -> dict[str, Any]:
    require(env.get('GITHUB_ACTIONS') == 'true' and env.get('RUNNER_OS') == 'Windows'
            and env.get('RUNNER_ARCH') == 'X64'
            and env.get('FOREGROUND_RUNNER') == 'github-hosted', 'hostedContextRequired')
    require(env.get('GITHUB_EVENT_NAME') == 'push'
            and env.get('GITHUB_REPOSITORY') == REPOSITORY
            and env.get('GITHUB_REPOSITORY_ID') == str(REPOSITORY_ID)
            and env.get('GITHUB_REF') == REF, 'pushContextMismatch')
    require(env.get('GITHUB_WORKFLOW_REF') == REPOSITORY + '/.github/workflows/foreground.yml@' + REF,
            'workflowRefMismatch')
    revision = env.get('GITHUB_SHA', '')
    require(re.fullmatch(r'[0-9a-f]{40}', revision), 'invalidQaSha')
    require(all(re.fullmatch(r'[1-9][0-9]{0,19}', env.get(k, ''))
                for k in ('GITHUB_RUN_ID', 'GITHUB_RUN_ATTEMPT')), 'invalidRunIdentity')
    require(isinstance(payload, dict), 'invalidPushPayload')
    repo, head = payload.get('repository'), payload.get('head_commit')
    require(isinstance(repo, dict) and repo.get('full_name') == REPOSITORY
            and type(repo.get('id')) is int and repo['id'] == REPOSITORY_ID,
            'payloadRepositoryMismatch')
    require(payload.get('ref') == REF and payload.get('deleted') is False,
            'payloadRefMismatch')
    require(isinstance(head, dict) and head.get('id') == revision
            and payload.get('after') == revision, 'payloadHeadMismatch')
    message = head.get('message')
    require(isinstance(message, str) and 0 < len(message) <= 65536, 'invalidPushMessage')
    assert isinstance(message, str)
    commits = payload.get('commits')
    require(isinstance(commits, list), 'invalidPushCommits')
    matches = [item for item in commits if isinstance(item, dict) and item.get('id') == revision]
    require(len(matches) == 1 and matches[0].get('message') == message, 'pushCommitMismatch')
    repository_root(root)
    require(git(root, 'rev-parse', 'HEAD').decode().strip() == revision, 'checkoutHeadMismatch')
    require(commit_message(root, revision) == message, 'commitMessageMismatch')
    matched = message == OBSERVATION_MESSAGE
    return dict(selectorVersion=1, phase='layout',
                requestedPhase='observation' if matched else 'layout',
                observationEnabled=OBSERVATION_ENABLED, exactMessageMatched=matched,
                commitMessageSha256=sha(message.encode()), commit=revision,
                run=env['GITHUB_RUN_ID'], runAttempt=env['GITHUB_RUN_ATTEMPT'])


def blobs(root: Path, revision: str, paths: list[str]) -> dict[str, bytes]:
    require(bool(paths), 'emptyBlobInventory')
    data = subprocess.run(
        ['git', '-C', str(root), 'cat-file', '--batch'],
        input=''.join(revision + ':' + p + '\n' for p in paths).encode(),
        check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=90).stdout
    result: dict[str, bytes] = {}
    offset = 0
    for path in paths:
        end = data.find(b'\n', offset)
        header = data[offset:end].split()
        require(end >= offset and len(header) == 3 and header[1] == b'blob', 'gitBlobMissing')
        size = int(header[2])
        start = end + 1
        require(data[start + size:start + size + 1] == b'\n', 'invalidGitBatch')
        result[path] = data[start:start + size]
        offset = start + size + 1
    require(offset == len(data), 'extraGitBatchData')
    return result


def read_manifest(path: Path) -> dict[str, Any]:
    value = strict_json(path.read_bytes())
    require(isinstance(value, dict) and set(value) == {
        'schemaVersion', 'candidate', 'identity', 'sdk', 'checkoutPolicy', 'inputs',
        'fonts', 'sourceTreeSha256', 'pubspecLockSha256', 'requiredCases'}, 'invalidManifest')
    require(type(value['schemaVersion']) is int and value['schemaVersion'] == 1
            and value['checkoutPolicy'] == 'exactGitBlobBytesLF'
            and value['requiredCases'] == list(CASES), 'invalidManifestContract')
    inputs = value['inputs']
    require(isinstance(inputs, dict) and len(inputs) > 200, 'emptyCandidateInventory')
    for name, info in inputs.items():
        require(isinstance(name, str) and (name.startswith('app/')
                or name == '.github/workflows/build.yml') and all(
                    part not in ('', '.', '..') for part in name.split('/'))
                and not any(char in name for char in ('\\', ':', '\n', '\r', '\0')),
                'invalidInputPath')
        require(isinstance(info, dict) and set(info) == {'sha256', 'bytes'}
                and isinstance(info['sha256'], str)
                and re.fullmatch(r'[0-9a-f]{64}', info['sha256'])
                and type(info['bytes']) is int and info['bytes'] >= 0, 'invalidInputDigest')
    candidate = value['candidate']
    require(candidate == dict(commit='bd348b8c93d49ccfc9d29208efe439d2a2d5dfbe',
                run='52732801688', runAttempt='1', windowsArtifact='18231999534',
                windowsArchiveSha256='d892928483984f1e259c7820a2fed1ee551123d89da94cd06a1932ad39143afd'),
            'candidateIdentityMismatch')
    sdk = value['sdk']
    require(sdk == dict(frameworkVersion='3.50.3',
                frameworkRevision='493b58a7f990b9f69491a0116208c713946ece77',
                dartSdkVersion='3.14.3',
                archiveSha256='83e0f5179acbef95a2f01db609753820296834fb7b4e15907a425726fb9963b3'),
            'sdkContractMismatch')
    require(value['sourceTreeSha256'] == '289d505f7b80e67da8c1190515bb488aa9a3781c3602a13791bc73bddb326902'
            and value['pubspecLockSha256'] == '92c9737003a94a4fd59288c731de5aa980938172c7a034eca8570b6a292291c5',
            'candidateFingerprintMismatch')
    require(value['identity'] == dict(schemaVersion=1, kind='ci', appVersion='1.0.0+1',
                commit=candidate['commit'], run=candidate['run'], runAttempt=candidate['runAttempt'],
                flutterVersion=sdk['frameworkVersion'], frameworkRevision=sdk['frameworkRevision'],
                dartVersion=sdk['dartSdkVersion'], pubspecLockSha256=value['pubspecLockSha256'],
                sourceTreeSha256=value['sourceTreeSha256']), 'fixtureIdentityMismatch')
    require(value['fonts'] == ['app/assets/fonts/NotoSansSC.ttf', 'app/assets/fonts/MaShanZheng.ttf']
            and all(p in inputs for p in value['fonts']), 'fontInventoryMismatch')
    return value


def owned_path(root: Path, relative: str) -> Path:
    path = root / relative
    require(path.resolve().is_relative_to(root.resolve()) and path != root, 'unsafeOwnedPath')
    for item in [path, *path.parents]:
        if item == root.parent:
            break
        require(not item.is_symlink(), 'symlinkRefused')
        if item.exists():
            require(not (getattr(item.stat(), 'st_file_attributes', 0) & 0x400), 'reparsePointRefused')
    return path


def verify_inputs(root: Path, manifest: dict[str, Any], *, copied: bool) -> dict[str, Any]:
    repository_root(root)
    paths = sorted(manifest['inputs'])
    tracked = git(root, 'ls-files', '-z', '--', 'app', '.github/workflows/build.yml').decode().split('\0')
    require(sorted(p for p in tracked if p) == paths, 'trackedInventoryChanged')
    candidate = blobs(root, manifest['candidate']['commit'], paths)
    current = blobs(root, 'HEAD', paths)
    for relative in paths:
        expected = manifest['inputs'][relative]
        original = candidate[relative]
        require(len(original) == expected['bytes'] and sha(original) == expected['sha256'],
                'candidateBlobMismatch')
        require(current[relative] == original, 'qaCandidateBlobMismatch')
    for relative in paths:
        path = owned_path(root, relative)
        require(path.is_file() and path.read_bytes() == candidate[relative], 'actualInputBytesMismatch')
    for path in (root / 'app').rglob('*'):
        relative = path.relative_to(root).as_posix()
        owned_path(root, relative)
        if path.is_file() and relative not in manifest['inputs']:
            require(relative == RESERVED and copied or any(
                relative == item or relative.startswith(item + '/') for item in GENERATED),
                'unexpectedGeneratedInput')
        elif path.is_dir():
            require(any(relative == item or relative.startswith(item + '/') for item in GENERATED)
                    or any(item.startswith(relative + '/') for item in manifest['inputs'])
                    or copied and RESERVED.startswith(relative + '/'), 'unexpectedGeneratedDirectory')
    source = owned_path(root, HARNESS)
    require(source.is_file(), 'harnessMissing')
    if copied:
        require(owned_path(root, RESERVED).read_bytes() == source.read_bytes(), 'harnessCopyMismatch')
    else:
        require(not owned_path(root, RESERVED).exists(), 'reservedPathConflict')
    spec = importlib.util.spec_from_file_location('_qa_bound_source_fingerprint', root / 'app/tool/source_fingerprint.py')
    require(spec is not None and spec.loader is not None, 'fingerprintLoaderMissing')
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    processes: list[subprocess.Popen[Any]] = []
    def fingerprint_process(*args: Any, **kwargs: Any) -> subprocess.Popen[Any]:
        process = subprocess.Popen(*args, **kwargs)
        processes.append(process)
        return process
    # Preserve the frozen algorithm and close the handles it leaves to its caller.
    setattr(module, 'subprocess', SimpleNamespace(check_output=subprocess.check_output,
                                                Popen=fingerprint_process, PIPE=subprocess.PIPE))
    try:
        require(module.source_tree_sha256(root / 'app') == manifest['sourceTreeSha256'], 'sourceFingerprintMismatch')
    finally:
        for process in processes:
            try:
                if process.poll() is None:
                    process.kill()
                process.wait(timeout=10)
            finally:
                for stream in (process.stdin, process.stdout, process.stderr):
                    if stream is not None:
                        stream.close()
    require(module.text_digest(root / 'app/pubspec.lock') == manifest['pubspecLockSha256'], 'lockFingerprintMismatch')
    return dict(verified=True, fileCount=len(paths), sourceTreeSha256=manifest['sourceTreeSha256'],
                rawInventorySha256=sha(json.dumps(manifest['inputs'], sort_keys=True).encode()),
                harnessSha256=sha(source.read_bytes()), copied=copied)


def finite_number(value: Any, low: float, high: float) -> bool:
    return type(value) in (float, int) and math.isfinite(value) and low <= value <= high


def validate_case(value: Any, *, complete: bool = True) -> dict[str, Any]:
    require(isinstance(value, dict) and set(value) == {
        'case', 'width', 'height', 'textScale', 'fontLengths', 'copyCalls',
        'networkAttempts', 'completed', 'cleaned', 'rows'}, 'invalidCaseFields')
    name = value['case']
    require(isinstance(name, str) and name in CASES, 'unknownCase')
    dimensions = {'smallReachability': (750, 404), 'largeReachability': (1280, 720)}
    require((value['width'], value['height']) == dimensions.get(name, (1264, 681))
            and type(value['width']) is int and type(value['height']) is int,
            'invalidCaseDimensions')
    require(value['textScale'] == (1.12 if name == 'textScale112' else 1)
            and type(value['textScale']) in (int, float), 'invalidTextScale')
    lengths = value['fontLengths']
    require(isinstance(lengths, list) and 0 <= len(lengths) <= 3
            and all(type(x) is int and 1000 < x < 100000000 for x in lengths), 'invalidFontLoads')
    require(all(type(value[k]) is int and 0 <= value[k] <= 1000
                for k in ('copyCalls', 'networkAttempts'))
            and all(type(value[k]) is bool for k in ('completed', 'cleaned')), 'invalidCaseState')
    rows = value['rows']
    stages = PRIMARY_STAGES if name == 'primaryShort' else KEYBOARD_STAGES
    if name == 'noticeRemoved':
        stages = ('home', 'noticeRemoved', *KEYBOARD_STAGES[1:])
    require(isinstance(rows, list) and len(rows) <= len(stages), 'invalidMeasurementCount')
    for row, stage in zip(rows, stages):
        require(isinstance(row, dict) and set(row) == {
            'stage', 'rect', 'point', 'containsPoint', 'hit', 'scrollOffset', 'dialog',
            'settings', 'targetFocus', 'textFocus', 'selectionBase', 'selectionExtent', 'textLength'}, 'invalidMeasurementFields')
        require(row['stage'] == stage, 'measurementOrderMismatch')
        for field, length in (('rect', 4), ('point', 2)):
            item = row[field]
            require(item is None or isinstance(item, list) and len(item) == length
                    and all(finite_number(x, -100000, 100000) for x in item), 'invalidGeometry')
        require(all(type(row[k]) is bool for k in ('containsPoint', 'hit', 'dialog', 'settings', 'targetFocus', 'textFocus'))
                and finite_number(row['scrollOffset'], 0, 100000), 'invalidMeasurementValue')
        rect, point = row['rect'], row['point']
        if rect is not None:
            require(rect[2] >= 0 and rect[3] >= 0, 'invalidRectangleSize')
        contains = bool(rect is not None and point is not None
                        and rect[0] <= point[0] < rect[0] + rect[2]
                        and rect[1] <= point[1] < rect[1] + rect[3])
        require(row['containsPoint'] is contains and (point is not None or row['hit'] is False),
                'geometryBooleanMismatch')
        require(all(type(row[k]) is int and -1 <= row[k] <= 100000
                    for k in ('selectionBase', 'selectionExtent', 'textLength')), 'invalidSelection')
    if not complete:
        return value
    require(len(lengths) == 3 and len(rows) == len(stages), 'incompleteCase')
    require(value['copyCalls'] == 1 and value['networkAttempts'] == 0
            and value['completed'] is True and value['cleaned'] is True, 'caseFailed')
    by_stage = {row['stage']: row for row in rows}
    require(by_stage['settingsOpened']['settings'] and by_stage['dialogClosed']['settings']
            and by_stage['dialogClosed']['targetFocus'] and not by_stage['homeRestored']['settings'],
            'settingsNavigationNotProven')
    require(by_stage['dialogOpened']['dialog'] and by_stage['textFocused']['textFocus'], 'focusNotProven')
    selected = by_stage['selected']
    require(selected['textFocus'] and selected['textLength'] > 0
            and {selected['selectionBase'], selected['selectionExtent']} == {0, selected['textLength']},
            'fullSelectionNotProven')
    require(not by_stage['dialogClosed']['dialog'] and not by_stage['homeRestored']['dialog']
            and by_stage['homeRestored']['scrollOffset'] == 0, 'homeNotRestored')
    if name == 'primaryShort':
        points = {'settingsTarget': [1183, 60], 'trackTarget': [1259, 625],
                  'diagnosticTarget': [124, 501], 'textTarget': [380, 235],
                  'barrierTarget': [20, 515], 'returnTarget': [128, 631]}
        for stage, point in points.items():
            row = by_stage[stage]
            require(row['point'] == point and row['rect'] is not None, 'primaryPointMismatch')
            require(row['containsPoint'] is (stage != 'barrierTarget'), 'primaryTargetMissed')
            if stage not in ('barrierTarget', 'trackTarget'):
                require(row['hit'], 'primaryHitNotProven')
        require(by_stage['trackScrolled']['scrollOffset'] > 0, 'trackDidNotScroll')
    else:
        require(all(row['point'] is None for row in rows), 'sensitivityFixedPointRefused')
    return value


def parse_test_output(data: bytes, *, complete: bool = True) -> list[dict[str, Any]]:
    require(0 < len(data) <= 32 * 1024 * 1024, 'invalidTestOutputSize')
    cases: dict[str, dict[str, Any]] = {}
    tests: dict[int, str] = {}
    ends: dict[int, dict[str, Any]] = {}
    done = False
    for line in data.decode('utf-8', errors='strict').splitlines():
        event = strict_json(line)
        require(isinstance(event, dict) and isinstance(event.get('type'), str), 'invalidTestEvent')
        require(not complete or not done, 'eventAfterTestCompletion')
        kind = event['type']
        if kind == 'testStart':
            test = event['test']
            identifier, name = test['id'], test['name']
            require(type(identifier) is int and identifier not in tests and isinstance(name, str), 'invalidTestStart')
            tests[identifier] = name
        elif kind == 'testDone':
            identifier = event.get('testID')
            require(type(identifier) is int and identifier in tests and identifier not in ends, 'invalidTestEnd')
            assert isinstance(identifier, int)
            if complete:
                require(event.get('result') == 'success' and event.get('skipped') is False,
                        'failedOrSkippedTest')
            ends[identifier] = event
        elif kind == 'error' and complete:
            raise Refused('flutterTestError')
        elif kind == 'print' and isinstance(event.get('message'), str):
            message = event['message']
            if message.startswith('DIAGNOSTIC_LAYOUT '):
                value = validate_case(strict_json(message[len('DIAGNOSTIC_LAYOUT '):]), complete=complete)
                require(value['case'] not in cases, 'duplicateCase')
                identifier = event.get('testID')
                require(type(identifier) is int, 'invalidPrintTestId')
                assert isinstance(identifier, int)
                require(tests.get(identifier) == 'qa diagnostic layout ' + value['case']
                        and identifier not in ends, 'caseTestMismatch')
                cases[value['case']] = value
        elif kind == 'done':
            require(not done and (not complete or event.get('success') is True), 'invalidTestCompletion')
            done = True
    require(list(cases) == list(CASES[:len(cases)]), 'caseOrderMismatch')
    if not complete:
        return list(cases.values())
    expected = {'qa diagnostic layout ' + name for name in CASES}
    require(done and set(cases) == set(CASES) and set(tests) == set(ends)
            and expected.issubset(set(tests.values())), 'missingRequiredCases')
    actual = [name for name in tests.values() if name.startswith('qa diagnostic layout ')]
    require(len(actual) == len(CASES) and set(actual) == expected, 'testCaseInventoryMismatch')
    return [cases[name] for name in CASES]


class WindowsJob:
    """Start each command suspended, assign a job, then resume its sole thread."""
    def __init__(self) -> None:
        require(os.name == 'nt', 'windowsRunnerRequired')
        self.kernel = c.WinDLL('kernel32', use_last_error=True)
        signatures = {
            'CreateJobObjectW': ([c.c_void_p, w.LPCWSTR], w.HANDLE),
            'AssignProcessToJobObject': ([w.HANDLE, w.HANDLE], w.BOOL),
            'SetInformationJobObject': ([w.HANDLE, c.c_int, c.c_void_p, w.DWORD], w.BOOL),
            'TerminateJobObject': ([w.HANDLE, w.UINT], w.BOOL),
            'QueryInformationJobObject': ([w.HANDLE, c.c_int, c.c_void_p, w.DWORD, c.c_void_p], w.BOOL),
            'CreateToolhelp32Snapshot': ([w.DWORD, w.DWORD], w.HANDLE),
            'Thread32First': ([w.HANDLE, c.c_void_p], w.BOOL),
            'Thread32Next': ([w.HANDLE, c.c_void_p], w.BOOL),
            'OpenThread': ([w.DWORD, w.BOOL, w.DWORD], w.HANDLE),
            'OpenProcess': ([w.DWORD, w.BOOL, w.DWORD], w.HANDLE),
            'WaitForSingleObject': ([w.HANDLE, w.DWORD], w.DWORD),
            'ResumeThread': ([w.HANDLE], w.DWORD),
            'CloseHandle': ([w.HANDLE], w.BOOL),
        }
        for name, (args, result) in signatures.items():
            function = getattr(self.kernel, name)
            function.argtypes, function.restype = args, result

    def kill_on_close(self, job: Any) -> None:
        class Limits(c.Structure):
            _fields_ = [('processTime', c.c_longlong), ('jobTime', c.c_longlong),
                        ('flags', w.DWORD), ('minimumWorkingSet', c.c_size_t),
                        ('maximumWorkingSet', c.c_size_t), ('activeProcessLimit', w.DWORD),
                        ('affinity', c.c_size_t), ('priority', w.DWORD), ('scheduling', w.DWORD)]
        class Io(c.Structure):
            _fields_ = [(name, c.c_ulonglong) for name in (
                'readOperations', 'writeOperations', 'otherOperations',
                'readBytes', 'writeBytes', 'otherBytes')]
        class Extended(c.Structure):
            _fields_ = [('basic', Limits), ('io', Io), ('processMemory', c.c_size_t),
                        ('jobMemory', c.c_size_t), ('peakProcessMemory', c.c_size_t),
                        ('peakJobMemory', c.c_size_t)]
        limits = Extended()
        limits.basic.flags = 0x2000  # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        require(self.kernel.SetInformationJobObject(job, 9, c.byref(limits), c.sizeof(limits)),
                'jobLimitConfigurationFailed')

    def drain(self, job: Any, timeout: float = 10) -> None:
        deadline = time.monotonic() + timeout
        while self.active(job):
            require(time.monotonic() < deadline, 'ownedDescendantsRemain')
            time.sleep(0.05)

    def process_handles(self, job: Any) -> list[Any]:
        class ProcessList(c.Structure):
            _fields_ = [('assigned', w.DWORD), ('count', w.DWORD), ('ids', c.c_size_t * 512)]
        value = ProcessList()
        require(self.kernel.QueryInformationJobObject(job, 3, c.byref(value), c.sizeof(value), None),
                'jobProcessListFailed')
        require(value.count <= 512 and value.assigned == value.count, 'jobProcessInventoryOverflow')
        handles: list[Any] = []
        try:
            for pid in value.ids[:value.count]:
                handle = self.kernel.OpenProcess(0x00100000, False, pid)  # SYNCHRONIZE
                if not handle and c.get_last_error() == 87:
                    continue  # The listed process exited before OpenProcess.
                require(handle, 'ownedProcessOpenFailed')
                handles.append(handle)
            return handles
        except Exception:
            for handle in handles:
                self.kernel.CloseHandle(handle)
            raise

    def resume(self, pid: int) -> None:
        class Thread(c.Structure):
            _fields_ = [('size', w.DWORD), ('usage', w.DWORD), ('id', w.DWORD),
                        ('owner', w.DWORD), ('base', w.LONG), ('delta', w.LONG), ('flags', w.DWORD)]
        snapshot = self.kernel.CreateToolhelp32Snapshot(4, 0)
        require(snapshot and snapshot != c.c_void_p(-1).value, 'threadSnapshotFailed')
        try:
            entry = Thread(size=c.sizeof(Thread))
            found: list[int] = []
            more = self.kernel.Thread32First(snapshot, c.byref(entry))
            while more:
                if entry.owner == pid:
                    found.append(entry.id)
                more = self.kernel.Thread32Next(snapshot, c.byref(entry))
            require(len(found) == 1, 'suspendedThreadMismatch')
            thread = self.kernel.OpenThread(2, False, found[0])
            require(thread, 'threadOpenFailed')
            try:
                require(self.kernel.ResumeThread(thread) == 1, 'threadResumeFailed')
            finally:
                require(self.kernel.CloseHandle(thread), 'threadCloseFailed')
        finally:
            require(self.kernel.CloseHandle(snapshot), 'snapshotCloseFailed')

    def active(self, job: Any) -> int:
        class Accounting(c.Structure):
            _fields_ = [('user', c.c_longlong), ('kernel', c.c_longlong),
                        ('periodUser', c.c_longlong), ('periodKernel', c.c_longlong),
                        ('faults', w.DWORD), ('total', w.DWORD),
                        ('active', w.DWORD), ('terminated', w.DWORD)]
        value = Accounting()
        require(self.kernel.QueryInformationJobObject(job, 1, c.byref(value), c.sizeof(value), None),
                'jobQueryFailed')
        return value.active

    def run(self, command: list[str], cwd: Path, log: Path, timeout: int) -> dict[str, Any]:
        started = time.monotonic()
        job = self.kernel.CreateJobObjectW(None, None)
        require(job, 'jobCreationFailed')
        process: subprocess.Popen[bytes] | None = None
        assigned = False
        clean = False
        exit_code = 1
        cleanup_failure: str | None = None
        handles: list[Any] = []
        try:
            self.kill_on_close(job)
            with log.open('xb') as stream:
                # A .bat is interpreted only by cmd with validated, task-owned arguments.
                line = subprocess.list2cmdline(command)
                args = '"' + os.environ['COMSPEC'] + '" /d /s /c "' + line + '"'
                process = subprocess.Popen(args, cwd=cwd, stdin=subprocess.DEVNULL,
                                           stdout=stream, stderr=subprocess.STDOUT,
                                           creationflags=0x00000004 | 0x08000000)
                require(self.kernel.AssignProcessToJobObject(job, int(getattr(process, '_handle'))), 'jobAssignmentFailed')
                assigned = True
                self.resume(process.pid)
                try:
                    exit_code = process.wait(timeout=timeout)
                except subprocess.TimeoutExpired:
                    exit_code = 124
        finally:
            try:
                try:
                    if process is not None:
                        if assigned:
                            handles = self.process_handles(job)
                            if self.active(job):
                                require(self.kernel.TerminateJobObject(job, 1), 'ownedJobTerminationFailed')
                        elif not assigned and process.poll() is None:
                            process.kill()
                        process.wait(timeout=10)
                        for handle in handles:
                            require(self.kernel.WaitForSingleObject(handle, 10000) == 0,
                                    'ownedProcessWaitFailed')
                    if assigned:
                        self.drain(job)
                    clean = not assigned or self.active(job) == 0
                    require(clean, 'ownedDescendantsRemain')
                finally:
                    closed = all([bool(self.kernel.CloseHandle(handle)) for handle in handles])
                    closed = bool(self.kernel.CloseHandle(job)) and closed
                    require(closed, 'jobCloseFailed')
            except Exception as error:
                clean = False
                cleanup_failure = str(error) if isinstance(error, Refused) else 'operationFailed'
        status: dict[str, Any] = dict(exitCode=exit_code, cleaned=clean,
                                     elapsedSeconds=round(time.monotonic() - started, 3))
        if cleanup_failure is not None:
            status['cleanupFailure'] = cleanup_failure
        return status


def execute_layout(root: Path, manifest: dict[str, Any], sdk: Path, archive: Path,
                   scratch: Path, selection: dict[str, Any],
                   runner: Any | None = None) -> tuple[dict[str, Any], int]:
    result: dict[str, Any] = dict(schemaVersion=1, evidenceRole='layoutOnly',
        candidate=manifest['candidate'], workflow=selection, passed=False,
        observationAttempted=False, observationSeconds=0, checkpoints=[], commands=[],
        cases=[], cleanup=dict(copyRemoved=False, generatedRemoved=False, processes=False),
        gap='asyncCrashPreReadNotControllable')
    stage = 'inputs'
    failure_code = 1
    created_copy = False
    generated_owned: list[str] = []
    checked = False
    try:
        require(selection.get('phase') == 'layout' and selection.get('observationEnabled') is False,
                'observationClosed')
        require(not scratch.exists(), 'scratchPathConflict')
        scratch.mkdir(parents=True)
        result['checkpoints'].append(dict(stage='beforeCopy', **verify_inputs(root, manifest, copied=False)))
        checked = True
        for relative in GENERATED:
            require(not owned_path(root, relative).exists(), 'generatedPathConflict')
        generated_owned = list(GENERATED)
        stage = 'sdk'
        require(archive.is_file() and file_sha(archive) == manifest['sdk']['archiveSha256'],
                'sdkArchiveMismatch')
        flutter = sdk.resolve() / 'bin/flutter.bat'
        dart = sdk.resolve() / 'bin/cache/dart-sdk/bin/dart.exe'
        require(flutter.is_file() and dart.is_file(), 'sdkExecutableMissing')
        material = sdk / 'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'
        require(material.is_file(), 'materialFontMissing')
        executor = WindowsJob() if runner is None else runner
        def command(name: str, args: list[str], timeout: int = 300) -> bytes:
            log = scratch / (name + '.log')
            try:
                status = executor.run(args, root / 'app', log, timeout)
            except Exception as error:
                result['commands'].append(dict(stage=name, exitCode=1, cleaned=False))
                raise Refused('commandExecutionFailed') from error
            result['commands'].append(dict(stage=name, **status))
            require(type(status.get('exitCode')) is int
                    and -0x80000000 <= status['exitCode'] <= 0xffffffff, 'invalidCommandExitCode')
            if status['exitCode'] != 0:
                nonlocal failure_code
                failure_code = status['exitCode']
                if name == 'tests' and log.is_file():
                    try:
                        result['cases'] = parse_test_output(log.read_bytes(), complete=False)
                    except Exception:
                        result['caseEvidenceFailure'] = 'invalidPartialMeasurements'
                raise Refused('commandFailed')
            require(status.get('cleaned') is True, 'commandCleanupFailed')
            return log.read_bytes()
        machine = strict_json(command('sdk', [str(flutter), '--version', '--machine']))
        require(isinstance(machine, dict) and all(machine.get(k) == manifest['sdk'][k]
                for k in ('frameworkVersion', 'frameworkRevision', 'dartSdkVersion')), 'sdkVersionMismatch')
        result['sdk'] = {k: machine[k] for k in ('frameworkVersion', 'frameworkRevision', 'dartSdkVersion')}
        result['sdk']['archiveSha256'] = manifest['sdk']['archiveSha256']
        font_bytes = [
            material.read_bytes(), (root / manifest['fonts'][0]).read_bytes(),
            (root / manifest['fonts'][1]).read_bytes()]
        result['fontSha256'] = [sha(data) for data in font_bytes]
        target = owned_path(root, RESERVED)
        with target.open('xb') as stream:
            stream.write((root / HARNESS).read_bytes())
        created_copy = True
        verify_inputs(root, manifest, copied=True)
        stage = 'pubGet'
        def checkpoint(name: str) -> None:
            preserving_failure = sys.exc_info()[0] is not None
            try:
                result['checkpoints'].append(dict(stage=name, **verify_inputs(root, manifest, copied=True)))
            except Exception:
                result['checkpoints'].append(dict(stage=name, verified=False, code='inputVerificationFailed'))
                if not preserving_failure:
                    raise
        try:
            command('pubGet', [str(flutter), 'pub', 'get', '--enforce-lockfile'])
        finally:
            checkpoint('afterPubGet')
        stage = 'format'
        command('format', [str(dart), 'format', '--output=none', '--set-exit-if-changed', RESERVED[4:]])
        stage = 'analyze'
        command('analyze', [str(flutter), 'analyze', '--no-pub', RESERVED[4:]])
        stage = 'tests'
        try:
            fixture = base64.b64encode(json.dumps(manifest['identity'], separators=(',', ':')).encode()).decode('ascii')
            data = command('tests', [str(flutter), 'test', '--no-pub', RESERVED[4:], '--reporter=json',
                '--dart-define=QA_LAYOUT_IDENTITY=' + fixture], 600)
            result['cases'] = parse_test_output(data, complete=False)
            result['cases'] = parse_test_output(data)
            for case in result['cases']:
                require(case['fontLengths'] == [len(value) for value in font_bytes], 'loadedFontSizeMismatch')
            assets = root / 'app/build/unit_test_assets'
            actual_fonts = [assets / 'fonts/MaterialIcons-Regular.otf',
                            assets / 'assets/fonts/NotoSansSC.ttf', assets / 'assets/fonts/MaShanZheng.ttf']
            require(all(p.is_file() and p.read_bytes() == expected
                        for p, expected in zip(actual_fonts, font_bytes)), 'bundledFontMismatch')
        finally:
            checkpoint('afterTests')
        stage = 'complete'
    except Exception as error:
        result['failure'] = dict(stage=stage, code=str(error) if isinstance(error, Refused) else 'operationFailed')
    finally:
        errors: list[str] = []
        if created_copy:
            try:
                target = owned_path(root, RESERVED)
                require(target.is_file() and target.read_bytes() == (root / HARNESS).read_bytes(), 'copyChangedBeforeRemoval')
                target.unlink()
                result['cleanup']['copyRemoved'] = True
            except Exception:
                errors.append('copyCleanupFailed')
        for relative in reversed(generated_owned):
            try:
                path = owned_path(root, relative)
                if path.is_dir():
                    shutil.rmtree(path)
                elif path.exists():
                    path.unlink()
            except Exception:
                errors.append('generatedCleanupFailed')
        result['cleanup']['generatedRemoved'] = bool(generated_owned) and not any(
            (root / p).exists() for p in generated_owned)
        result['cleanup']['processes'] = bool(result['commands']) and all(
            command.get('cleaned') is True for command in result['commands'])
        if checked:
            try:
                result['checkpoints'].append(dict(stage='afterRemoval', **verify_inputs(root, manifest, copied=False)))
            except Exception:
                errors.append('finalInputVerificationFailed')
        result['cleanupFailures'] = errors
        result['passed'] = stage == 'complete' and not errors and all(result['cleanup'].values())
    return result, 0 if result['passed'] else failure_code


def write_exclusive(path: Path, value: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('x', encoding='utf-8', newline='\n') as stream:
        json.dump(value, stream, sort_keys=True, ensure_ascii=True, indent=2, allow_nan=False)
        stream.write('\n')


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('select', 'run'))
    parser.add_argument('--sdk', type=Path)
    parser.add_argument('--sdk-archive', type=Path)
    args = parser.parse_args()
    temp = Path(os.environ['RUNNER_TEMP'])
    output = temp / 'diagnostic-layout-evidence/layout.json'
    try:
        payload = strict_json(Path(os.environ['GITHUB_EVENT_PATH']).read_bytes())
        selection = select_phase(ROOT, payload, os.environ)
        if args.action == 'select':
            with Path(os.environ['GITHUB_OUTPUT']).open('a', encoding='utf-8') as stream:
                stream.write('phase=layout\nobservation_enabled=false\n')
            return 0
        require(args.sdk is not None and args.sdk_archive is not None, 'sdkArgumentsMissing')
        assert args.sdk is not None and args.sdk_archive is not None
        manifest = read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        result, code = execute_layout(ROOT, manifest, args.sdk, args.sdk_archive,
                                      temp / 'diagnostic-layout-private', selection)
    except Exception as error:
        result, code = dict(schemaVersion=1, evidenceRole='layoutOnly', passed=False,
            observationAttempted=False, observationSeconds=0,
            failure=dict(stage='context', code=str(error) if isinstance(error, Refused) else 'operationFailed')), 1
    write_exclusive(output, result)
    print(json.dumps(dict(passed=result['passed'], evidenceRole='layoutOnly', exitCode=code)))
    return code


if __name__ == '__main__':
    sys.exit(main())
