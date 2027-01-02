"""Run the pinned layout preflight without launching the release candidate."""
from __future__ import annotations

import argparse
import base64
import errno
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
import stat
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
MANIFEST_SHA256 = '8d5b48c4adc4b5d8c40029d95919c16b7837000a1875e05963d13d09bdf9c857'
RAW_INVENTORY_SHA256 = '1ba2cc290e21d2f32be19f6e02a85f9e2ccfbedc91774977ebc4f1a77c743dfd'
INPUT_COUNT = 269
INPUT_EVIDENCE_LIMIT = 32
INPUT_ORDERING = 'unicodeCodePointAscending'
INPUT_STATUSES = frozenset(('bytesChanged', 'missing', 'notRegular', 'pathRisk', 'readFailed'))
CHECKPOINT_STAGES = ('beforeCopy', 'afterCopy', 'afterPubGet', 'afterTests', 'afterRemoval')
MAX_INPUT_BYTES = 0x7fffffffffffffff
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


class BoundManifest(dict[str, Any]):
    raw_sha256: str


class InputMismatch(Refused):
    def __init__(self, evidence: dict[str, Any]):
        super().__init__('actualInputBytesMismatch')
        self.evidence = evidence


class InputEvidenceFailure(Refused):
    def __init__(self):
        super().__init__('inputEvidenceCollectionFailed')


class InputReadProblem(Exception):
    def __init__(self, status: str):
        self.status = status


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
    raw = path.read_bytes()
    value = strict_json(raw)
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
    require(sha(raw) == MANIFEST_SHA256, 'manifestBytesMismatch')
    bound = BoundManifest(value)
    bound.raw_sha256 = sha(raw)
    input_binding(bound)
    return bound


def input_binding(manifest: dict[str, Any]) -> dict[str, Any]:
    require(isinstance(manifest, BoundManifest)
            and manifest.raw_sha256 == MANIFEST_SHA256, 'unboundManifest')
    # Preserve the original algorithm, including json.dumps default whitespace.
    digest = sha(json.dumps(manifest['inputs'], sort_keys=True).encode('utf-8'))
    require(len(manifest['inputs']) == INPUT_COUNT and digest == RAW_INVENTORY_SHA256,
            'manifestInventoryMismatch')
    return dict(manifestSha256=MANIFEST_SHA256, rawInventorySha256=digest,
                fileCount=INPUT_COUNT, ordering=INPUT_ORDERING, limit=INPUT_EVIDENCE_LIMIT)


def check_input_stat(info: os.stat_result, *, final: bool) -> None:
    if stat.S_ISLNK(info.st_mode) or getattr(info, 'st_file_attributes', 0) & 0x400:
        raise InputReadProblem('pathRisk')
    if final:
        if not stat.S_ISREG(info.st_mode):
            raise InputReadProblem('notRegular')
        if info.st_nlink != 1:
            raise InputReadProblem('pathRisk')
    elif not stat.S_ISDIR(info.st_mode):
        raise InputReadProblem('pathRisk')


class InputHandleInfo(c.Structure):
    _fields_ = [('attributes', w.DWORD), ('created', w.FILETIME),
                ('accessed', w.FILETIME), ('written', w.FILETIME),
                ('volume', w.DWORD), ('sizeHigh', w.DWORD), ('sizeLow', w.DWORD),
                ('links', w.DWORD), ('indexHigh', w.DWORD), ('indexLow', w.DWORD)]


def windows_input_bytes(path: Path) -> bytes:
    kernel = getattr(c, 'WinDLL')('kernel32', use_last_error=True)
    kernel.CreateFileW.argtypes = [w.LPCWSTR, w.DWORD, w.DWORD, c.c_void_p, w.DWORD, w.DWORD, w.HANDLE]
    kernel.CreateFileW.restype = w.HANDLE
    kernel.GetFileInformationByHandle.argtypes = [w.HANDLE, c.POINTER(InputHandleInfo)]
    kernel.GetFileInformationByHandle.restype = w.BOOL
    kernel.GetFileType.argtypes = [w.HANDLE]
    kernel.GetFileType.restype = w.DWORD
    kernel.CloseHandle.argtypes = [w.HANDLE]
    kernel.CloseHandle.restype = w.BOOL
    handles: list[Any] = []
    try:
        # Pin every ancestor and the file without share-write or share-delete.
        # OPEN_REPARSE_POINT inspects each component before any byte read.
        for item in [*reversed(path.parents), path]:
            final = item == path
            check_input_stat(item.lstat(), final=final)
            handle = kernel.CreateFileW(str(item), 0x80000000 if final else 0x80,
                                        1, None, 3, 0x02200000, None)
            if handle == c.c_void_p(-1).value:
                raise c.WinError(c.get_last_error())
            handles.append(handle)
            info = InputHandleInfo()
            if not kernel.GetFileInformationByHandle(handle, c.byref(info)):
                raise c.WinError(c.get_last_error())
            if info.attributes & 0x400:
                raise InputReadProblem('pathRisk')
            if final:
                if info.attributes & 0x10 or kernel.GetFileType(handle) != 1:
                    raise InputReadProblem('notRegular')
                if info.links != 1:
                    raise InputReadProblem('pathRisk')
            elif not info.attributes & 0x10:
                raise InputReadProblem('pathRisk')
        # The complete path remains pinned while the read handle is open.
        return path.read_bytes()
    finally:
        closed = [bool(kernel.CloseHandle(handle)) for handle in reversed(handles)]
        if not all(closed):
            raise InputReadProblem('readFailed')


def posix_input_bytes(path: Path) -> bytes:
    nofollow, directory = getattr(os, 'O_NOFOLLOW', 0), getattr(os, 'O_DIRECTORY', 0)
    if not nofollow or not directory:
        raise InputReadProblem('pathRisk')
    handles: list[int] = []
    try:
        parent = os.open(path.anchor, os.O_RDONLY | directory | nofollow)
        handles.append(parent)
        for index, part in enumerate(path.parts[1:]):
            final = index == len(path.parts) - 2
            check_input_stat(os.stat(part, dir_fd=parent, follow_symlinks=False), final=final)
            flags = os.O_RDONLY | nofollow | (getattr(os, 'O_NONBLOCK', 0) if final else directory)
            handle = os.open(part, flags, dir_fd=parent)
            handles.append(handle)
            check_input_stat(os.fstat(handle), final=final)
            parent = handle
        with os.fdopen(os.dup(parent), 'rb') as stream:
            return stream.read()
    finally:
        for handle in reversed(handles):
            os.close(handle)


def safe_input_bytes(root: Path, relative: str) -> bytes:
    if (not isinstance(relative, str) or not relative or
            any(part in ('', '.', '..') for part in relative.split('/')) or
            any(char in relative for char in ('\\', ':', '\n', '\r', '\0'))):
        raise InputReadProblem('pathRisk')
    # absolute() is lexical. Do not resolve a link to collect diagnostic bytes.
    path = root.absolute() / relative
    try:
        return windows_input_bytes(path) if os.name == 'nt' else posix_input_bytes(path)
    except InputReadProblem:
        raise
    except OSError as error:
        status = ('missing' if error.errno == errno.ENOENT else
                  'pathRisk' if error.errno in (errno.ELOOP, errno.ENOTDIR) else 'readFailed')
        raise InputReadProblem(status) from None


def validate_input_evidence(value: Any, manifest: dict[str, Any]) -> dict[str, Any]:
    binding = input_binding(manifest)
    require(isinstance(value, dict) and set(value) == set(binding) | {
        'mismatchCount', 'truncated', 'mismatches'}, 'invalidInputEvidenceFields')
    require(all(type(value[key]) is type(expected) and value[key] == expected
                for key, expected in binding.items()), 'inputEvidenceBindingMismatch')
    count = value['mismatchCount']
    require(type(count) is int and 0 <= count <= INPUT_COUNT
            and type(value['truncated']) is bool
            and value['truncated'] is (count > INPUT_EVIDENCE_LIMIT), 'invalidInputEvidenceCount')
    records = value['mismatches']
    require(isinstance(records, list) and len(records) == min(count, INPUT_EVIDENCE_LIMIT),
            'invalidInputEvidenceLength')
    paths, previous = sorted(manifest['inputs']), -1
    for record in records:
        require(isinstance(record, dict) and set(record) == {
            'index', 'status', 'expectedBytes', 'expectedSha256', 'actualBytes', 'actualSha256'},
            'invalidInputMismatchFields')
        index = record['index']
        require(type(index) is int and previous < index < INPUT_COUNT, 'invalidInputMismatchIndex')
        previous = index
        expected = manifest['inputs'][paths[index]]
        require(type(record['expectedBytes']) is int and record['expectedBytes'] == expected['bytes']
                and record['expectedSha256'] == expected['sha256'], 'inputExpectedDigestMismatch')
        status = record['status']
        require(isinstance(status, str) and status in INPUT_STATUSES, 'invalidInputMismatchStatus')
        length, digest = record['actualBytes'], record['actualSha256']
        if status == 'bytesChanged':
            require(type(length) is int and 0 <= length <= MAX_INPUT_BYTES
                    and isinstance(digest, str) and re.fullmatch(r'[0-9a-f]{64}', digest)
                    and (length != expected['bytes'] or digest != expected['sha256']),
                    'invalidInputActualDigest')
        else:
            require(length is None and digest is None, 'unsafeInputActualDigest')
    require(previous + count - len(records) < INPUT_COUNT, 'invalidInputEvidenceCount')
    return value


def collect_input_evidence(root: Path, manifest: dict[str, Any],
                           candidate: dict[str, bytes]) -> dict[str, Any]:
    evidence = dict(**input_binding(manifest), mismatchCount=0, truncated=False, mismatches=[])
    for index, relative in enumerate(sorted(manifest['inputs'])):
        actual_length: int | None = None
        actual_digest: str | None = None
        try:
            actual = safe_input_bytes(root, relative)
            if actual == candidate[relative]:
                continue
            status = 'bytesChanged'
            actual_length, actual_digest = len(actual), sha(actual)
        except InputReadProblem as error:
            status = error.status
        evidence['mismatchCount'] += 1
        if len(evidence['mismatches']) < INPUT_EVIDENCE_LIMIT:
            expected = manifest['inputs'][relative]
            evidence['mismatches'].append(dict(index=index, status=status,
                expectedBytes=expected['bytes'], expectedSha256=expected['sha256'],
                actualBytes=actual_length, actualSha256=actual_digest))
    evidence['truncated'] = evidence['mismatchCount'] > INPUT_EVIDENCE_LIMIT
    return validate_input_evidence(evidence, manifest)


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
    try:
        evidence = collect_input_evidence(root, manifest, candidate)
    except Exception as error:
        raise InputEvidenceFailure() from error
    if evidence['mismatchCount']:
        raise InputMismatch(evidence)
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
                harnessSha256=sha(source.read_bytes()), copied=copied, inputEvidence=evidence)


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

    def run(self, command: list[str], cwd: Path, log: Path, timeout: int, *,
            env: Mapping[str, str] | None = None) -> dict[str, Any]:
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
                                           stdout=stream, stderr=subprocess.STDOUT, env=env,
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


def pub_environment(sdk: Path) -> dict[str, str]:
    environment = dict(os.environ)
    require(all(isinstance(key, str) and bool(key) and '=' not in key and '\0' not in key
                and isinstance(value, str) and '\0' not in value
                for key, value in environment.items()), 'invalidChildEnvironment')
    environment = {key: value for key, value in environment.items() if key.upper() != 'FLUTTER_ROOT'}
    environment['FLUTTER_ROOT'] = str(sdk.resolve())
    return environment


def execute_layout(root: Path, manifest: dict[str, Any], sdk: Path, archive: Path,
                   scratch: Path, selection: dict[str, Any],
                   runner: Any | None = None) -> tuple[dict[str, Any], int]:
    result: dict[str, Any] = dict(schemaVersion=1, evidenceRole='layoutOnly',
        candidate=manifest['candidate'], workflow=selection, passed=False,
        observationAttempted=False, observationSeconds=0, inputEvidenceVersion=1,
        dependencyPreparationVersion=1,
        inputEvidenceFailures=[], checkpoints=[], commands=[],
        cases=[], cleanup=dict(copyRemoved=False, generatedRemoved=False, processes=False),
        gap='asyncCrashPreReadNotControllable')
    stage = 'inputs'
    failure_code = 1
    created_copy = False
    generated_owned: list[str] = []
    checked = False
    def checkpoint(name: str, *, copied: bool, publish: bool = True, preserve: bool = False) -> bool:
        preserving_failure = preserve or sys.exc_info()[0] is not None
        try:
            summary = verify_inputs(root, manifest, copied=copied)
            try:
                validate_checkpoint(dict(stage=name, **summary), manifest)
            except Exception as error:
                raise InputEvidenceFailure() from error
        except Exception as error:
            code = safe_failure_code(error)
            evidence = error.evidence if isinstance(error, InputMismatch) else None
            if code == 'inputEvidenceCollectionFailed':
                result['inputEvidenceFailures'].append(dict(stage=name, code=code))
            result['checkpoints'].append(dict(stage=name, verified=False, code=code, inputEvidence=evidence))
            if not preserving_failure:
                raise
            return False
        if publish:
            result['checkpoints'].append(dict(stage=name, **summary))
        return True
    try:
        require(selection.get('phase') == 'layout' and selection.get('observationEnabled') is False,
                'observationClosed')
        require(not scratch.exists(), 'scratchPathConflict')
        scratch.mkdir(parents=True)
        checked = True
        checkpoint('beforeCopy', copied=False)
        for relative in GENERATED:
            require(not owned_path(root, relative).exists(), 'generatedPathConflict')
        generated_owned = list(GENERATED)
        stage = 'sdk'
        require(archive.is_file() and file_sha(archive) == manifest['sdk']['archiveSha256'],
                'sdkArchiveMismatch')
        sdk = sdk.resolve()
        flutter = sdk / 'bin/flutter.bat'
        dart = sdk / 'bin/cache/dart-sdk/bin/dart.exe'
        require(flutter.is_file() and dart.is_file(), 'sdkExecutableMissing')
        material = sdk / 'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'
        require(material.is_file(), 'materialFontMissing')
        executor = WindowsJob() if runner is None else runner
        def command(name: str, args: list[str], timeout: int = 300, *,
                    env: Mapping[str, str] | None = None) -> bytes:
            log = scratch / (name + '.log')
            try:
                status = executor.run(args, root / 'app', log, timeout, env=env)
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
        cache = strict_json((sdk / 'bin/cache/flutter.version.json').read_bytes())
        require(isinstance(cache, dict) and isinstance(cache.get('flutterVersion'), str)
                and cache['flutterVersion'] == machine['frameworkVersion'], 'sdkVersionMismatch')
        pub_env = pub_environment(sdk)
        result['sdk'] = {k: machine[k] for k in ('frameworkVersion', 'frameworkRevision', 'dartSdkVersion')}
        result['sdk']['archiveSha256'] = manifest['sdk']['archiveSha256']
        font_bytes = [
            material.read_bytes(), (root / manifest['fonts'][0]).read_bytes(),
            (root / manifest['fonts'][1]).read_bytes()]
        result['fontSha256'] = [sha(data) for data in font_bytes]
        stage = 'copy'
        target = owned_path(root, RESERVED)
        with target.open('xb') as stream:
            stream.write((root / HARNESS).read_bytes())
        created_copy = True
        checkpoint('afterCopy', copied=True, publish=False)
        stage = 'pubGet'
        try:
            command('pubGet', [str(dart), 'pub', 'get', '--enforce-lockfile'], env=pub_env)
        finally:
            checkpoint('afterPubGet', copied=True)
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
            checkpoint('afterTests', copied=True)
        stage = 'complete'
    except Exception as error:
        result['failure'] = dict(stage=stage, code=safe_failure_code(error))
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
        if checked and not checkpoint('afterRemoval', copied=False, preserve=True):
            errors.append('finalInputVerificationFailed')
            if 'failure' not in result:
                result['failure'] = dict(stage='finalInputs', code=result['checkpoints'][-1]['code'])
        result['cleanupFailures'] = errors
        result['passed'] = (stage == 'complete' and not errors and not result['inputEvidenceFailures']
                            and 'failure' not in result and all(result['cleanup'].values()))
    validate_layout_result(result, manifest)
    return result, 0 if result['passed'] else failure_code


FAILURE_CODES = frozenset((
    'actualInputBytesMismatch', 'bundledFontMismatch', 'candidateBlobMismatch',
    'candidateFingerprintMismatch', 'candidateIdentityMismatch', 'caseFailed', 'caseOrderMismatch',
    'caseTestMismatch', 'checkoutHeadMismatch', 'commandCleanupFailed', 'commandExecutionFailed',
    'commandFailed', 'commitMessageMismatch', 'copyChangedBeforeRemoval', 'duplicateCase',
    'duplicateJsonKey', 'emptyBlobInventory', 'emptyCandidateInventory', 'eventAfterTestCompletion',
    'extraGitBatchData', 'failedOrSkippedTest', 'fingerprintLoaderMissing', 'fixtureIdentityMismatch',
    'flutterTestError', 'focusNotProven', 'fontInventoryMismatch', 'fullSelectionNotProven',
    'generatedPathConflict', 'geometryBooleanMismatch', 'gitBlobMissing', 'harnessCopyMismatch',
    'harnessMissing', 'homeNotRestored', 'hostedContextRequired', 'incompleteCase',
    'inputEvidenceBindingMismatch', 'inputEvidenceCollectionFailed', 'inputExpectedDigestMismatch',
    'invalidCaseDimensions', 'invalidCaseFields', 'invalidCaseState', 'invalidChildEnvironment',
    'invalidCommandExitCode',
    'invalidFontLoads', 'invalidGeometry', 'invalidGitBatch', 'invalidGitCommit',
    'invalidInputActualDigest', 'invalidInputDigest', 'invalidInputEvidenceCount',
    'invalidInputEvidenceFields', 'invalidInputEvidenceLength', 'invalidInputMismatchFields',
    'invalidInputMismatchIndex', 'invalidInputMismatchStatus', 'invalidInputPath',
    'invalidLayoutEvidence', 'invalidManifest', 'invalidManifestContract', 'invalidMeasurementCount',
    'invalidMeasurementFields', 'invalidMeasurementValue', 'invalidPartialMeasurements',
    'invalidPrintTestId', 'invalidPushCommits', 'invalidPushMessage', 'invalidPushPayload',
    'invalidQaSha', 'invalidRectangleSize', 'invalidRunIdentity', 'invalidSelection',
    'invalidTestCompletion', 'invalidTestEnd', 'invalidTestEvent', 'invalidTestOutputSize',
    'invalidTestStart', 'invalidTextScale', 'jobAssignmentFailed', 'jobCloseFailed',
    'jobCreationFailed', 'jobLimitConfigurationFailed', 'jobProcessInventoryOverflow',
    'jobProcessListFailed', 'jobQueryFailed', 'loadedFontSizeMismatch', 'lockFingerprintMismatch',
    'manifestBytesMismatch', 'manifestInventoryMismatch', 'materialFontMissing',
    'measurementOrderMismatch', 'missingRequiredCases', 'nestedRepositoryMismatch', 'nonfiniteJson',
    'observationClosed', 'operationFailed', 'ownedDescendantsRemain', 'ownedJobTerminationFailed',
    'ownedProcessOpenFailed', 'ownedProcessWaitFailed', 'payloadHeadMismatch', 'payloadRefMismatch',
    'payloadRepositoryMismatch', 'primaryHitNotProven', 'primaryPointMismatch', 'primaryTargetMissed',
    'pushCommitMismatch', 'pushContextMismatch', 'qaCandidateBlobMismatch', 'reparsePointRefused',
    'reservedPathConflict', 'scratchPathConflict', 'sdkArchiveMismatch', 'sdkArgumentsMissing',
    'sdkContractMismatch', 'sdkExecutableMissing', 'sdkVersionMismatch', 'sensitivityFixedPointRefused',
    'settingsNavigationNotProven', 'snapshotCloseFailed', 'sourceFingerprintMismatch',
    'suspendedThreadMismatch', 'symlinkRefused', 'testCaseInventoryMismatch', 'threadCloseFailed',
    'threadOpenFailed', 'threadResumeFailed', 'threadSnapshotFailed', 'trackDidNotScroll',
    'trackedInventoryChanged', 'unboundManifest', 'unexpectedGeneratedDirectory',
    'unexpectedGeneratedInput', 'unknownCase', 'unsafeInputActualDigest', 'unsafeOwnedPath',
    'windowsRunnerRequired', 'workflowRefMismatch',
))


def safe_failure_code(error: Exception) -> str:
    return str(error) if isinstance(error, Refused) and str(error) in FAILURE_CODES else 'operationFailed'


def validate_checkpoint(value: Any, manifest: dict[str, Any]) -> dict[str, Any]:
    require(isinstance(value, dict) and value.get('stage') in CHECKPOINT_STAGES
            and type(value.get('verified')) is bool, 'invalidLayoutEvidence')
    if value['verified']:
        require(set(value) == {'stage', 'verified', 'fileCount', 'sourceTreeSha256',
                'rawInventorySha256', 'harnessSha256', 'copied', 'inputEvidence'}
                and type(value['fileCount']) is int and value['fileCount'] == INPUT_COUNT
                and value['sourceTreeSha256'] == manifest['sourceTreeSha256']
                and value['rawInventorySha256'] == RAW_INVENTORY_SHA256
                and isinstance(value['harnessSha256'], str)
                and re.fullmatch(r'[0-9a-f]{64}', value['harnessSha256'])
                and type(value['copied']) is bool
                and value['copied'] is (value['stage'] not in ('beforeCopy', 'afterRemoval')),
                'invalidLayoutEvidence')
        evidence = validate_input_evidence(value['inputEvidence'], manifest)
        require(evidence['mismatchCount'] == 0, 'invalidLayoutEvidence')
    else:
        require(set(value) == {'stage', 'verified', 'code', 'inputEvidence'}
                and isinstance(value['code'], str) and value['code'] in FAILURE_CODES,
                'invalidLayoutEvidence')
        if value['code'] == 'actualInputBytesMismatch':
            evidence = validate_input_evidence(value['inputEvidence'], manifest)
            require(evidence['mismatchCount'] > 0, 'invalidLayoutEvidence')
        else:
            require(value['inputEvidence'] is None, 'invalidLayoutEvidence')
    return value


def validate_layout_result(value: Any, manifest: dict[str, Any] | None = None) -> dict[str, Any]:
    base = {'schemaVersion', 'evidenceRole', 'passed', 'observationAttempted',
            'observationSeconds', 'inputEvidenceVersion', 'dependencyPreparationVersion',
            'inputEvidenceFailures', 'checkpoints'}
    execution = {'candidate', 'workflow', 'commands', 'cases', 'cleanup', 'cleanupFailures', 'gap'}
    optional = {'failure', 'sdk', 'fontSha256', 'caseEvidenceFailure'}
    require(isinstance(value, dict) and base <= set(value)
            and type(value['schemaVersion']) is int and value['schemaVersion'] == 1
            and type(value['inputEvidenceVersion']) is int and value['inputEvidenceVersion'] == 1
            and type(value['dependencyPreparationVersion']) is int and value['dependencyPreparationVersion'] == 1
            and value['evidenceRole'] == 'layoutOnly' and type(value['passed']) is bool
            and value['observationAttempted'] is False
            and type(value['observationSeconds']) is int and value['observationSeconds'] == 0,
            'invalidLayoutEvidence')
    if 'candidate' not in value:
        require(set(value) == base | {'failure'} and value['passed'] is False
                and value['checkpoints'] == [] and value['inputEvidenceFailures'] == []
                and isinstance(value['failure'], dict)
                and value['failure'].get('stage') == 'context', 'invalidLayoutEvidence')
    else:
        require(base | execution <= set(value) <= base | execution | optional, 'invalidLayoutEvidence')
        if manifest is None:
            manifest = read_manifest(ROOT / 'qa/layout/candidate_layout.json')
        input_binding(manifest)
        require(value['candidate'] == manifest['candidate']
                and value['gap'] == 'asyncCrashPreReadNotControllable', 'invalidLayoutEvidence')
        workflow = value['workflow']
        require(isinstance(workflow, dict) and {'phase', 'observationEnabled'} <= set(workflow)
                and set(workflow) <= {'selectorVersion', 'phase', 'requestedPhase', 'observationEnabled',
                    'exactMessageMatched', 'commitMessageSha256', 'commit', 'run', 'runAttempt'}
                and workflow['phase'] == 'layout' and type(workflow['observationEnabled']) is bool,
                'invalidLayoutEvidence')
        for field, item in workflow.items():
            if field == 'selectorVersion':
                require(type(item) is int and item == 1, 'invalidLayoutEvidence')
            elif field == 'requestedPhase':
                require(item in ('layout', 'observation'), 'invalidLayoutEvidence')
            elif field == 'exactMessageMatched':
                require(type(item) is bool, 'invalidLayoutEvidence')
            elif field in ('commitMessageSha256', 'commit', 'run', 'runAttempt'):
                pattern = (r'[0-9a-f]{64}' if field == 'commitMessageSha256' else
                           r'[0-9a-f]{40}' if field == 'commit' else r'[1-9][0-9]{0,19}')
                require(isinstance(item, str) and re.fullmatch(pattern, item), 'invalidLayoutEvidence')
        checkpoints = value['checkpoints']
        require(isinstance(checkpoints, list) and len(checkpoints) <= len(CHECKPOINT_STAGES),
                'invalidLayoutEvidence')
        previous, expected_failures, stopped = -1, [], False
        for checkpoint in checkpoints:
            validate_checkpoint(checkpoint, manifest)
            index = CHECKPOINT_STAGES.index(checkpoint['stage'])
            require(previous < index and (not stopped or checkpoint['stage'] == 'afterRemoval'),
                    'invalidLayoutEvidence')
            previous = index
            stopped = stopped or not checkpoint['verified']
            if checkpoint.get('code') == 'inputEvidenceCollectionFailed':
                expected_failures.append(dict(stage=checkpoint['stage'], code='inputEvidenceCollectionFailed'))
            if not checkpoint['verified']:
                limit = {'beforeCopy': 0, 'afterCopy': 1, 'afterPubGet': 2,
                         'afterTests': 5, 'afterRemoval': 5}[checkpoint['stage']]
                require(isinstance(value['commands'], list) and len(value['commands']) <= limit,
                        'invalidLayoutEvidence')
        require(value['inputEvidenceFailures'] == expected_failures, 'invalidLayoutEvidence')
        names = [item['stage'] for item in checkpoints]
        require(not names or names[0] == 'beforeCopy' and names[-1] == 'afterRemoval',
                'invalidLayoutEvidence')
        if 'afterCopy' in names:
            require(not checkpoints[names.index('afterCopy')]['verified']
                    and 'afterPubGet' not in names and 'afterTests' not in names, 'invalidLayoutEvidence')
        if 'afterTests' in names:
            require('afterPubGet' in names and checkpoints[names.index('afterPubGet')]['verified'],
                    'invalidLayoutEvidence')
        commands = value['commands']
        require(isinstance(commands, list) and len(commands) <= 5, 'invalidLayoutEvidence')
        for index, command in enumerate(commands):
            require(isinstance(command, dict) and {'stage', 'exitCode', 'cleaned'} <= set(command)
                    and set(command) <= {'stage', 'exitCode', 'cleaned', 'elapsedSeconds', 'cleanupFailure'}
                    and command['stage'] == ('sdk', 'pubGet', 'format', 'analyze', 'tests')[index]
                    and type(command['exitCode']) is int and -0x80000000 <= command['exitCode'] <= 0xffffffff
                    and type(command['cleaned']) is bool, 'invalidLayoutEvidence')
            if 'elapsedSeconds' in command:
                require(finite_number(command['elapsedSeconds'], 0, 3600), 'invalidLayoutEvidence')
            if 'cleanupFailure' in command:
                require(isinstance(command['cleanupFailure'], str)
                        and command['cleanupFailure'] in FAILURE_CODES and not command['cleaned'],
                        'invalidLayoutEvidence')
            require(command['exitCode'] == 0 and command['cleaned'] or index == len(commands) - 1,
                    'invalidLayoutEvidence')
        if commands:
            require(names and checkpoints[0]['verified'], 'invalidLayoutEvidence')
        require((len(commands) < 2 or 'afterPubGet' in names)
                and (len(commands) < 5 or 'afterTests' in names)
                and ('afterPubGet' not in names or len(commands) >= 2)
                and ('afterTests' not in names or len(commands) == 5)
                and ('afterCopy' not in names or len(commands) == 1
                     and commands[0]['exitCode'] == 0 and commands[0]['cleaned']), 'invalidLayoutEvidence')
        cases = value['cases']
        require(isinstance(cases, list) and len(cases) <= len(CASES), 'invalidLayoutEvidence')
        for index, case in enumerate(cases):
            validate_case(case, complete=False)
            require(case['case'] == CASES[index], 'invalidLayoutEvidence')
        cleanup = value['cleanup']
        require(isinstance(cleanup, dict) and set(cleanup) == {'copyRemoved', 'generatedRemoved', 'processes'}
                and all(type(item) is bool for item in cleanup.values())
                and isinstance(value['cleanupFailures'], list) and len(value['cleanupFailures']) <= 9
                and all(item in ('copyCleanupFailed', 'generatedCleanupFailed', 'finalInputVerificationFailed')
                        for item in value['cleanupFailures']), 'invalidLayoutEvidence')
        final_failed = any(item['stage'] == 'afterRemoval' and not item['verified'] for item in checkpoints)
        require(final_failed is ('finalInputVerificationFailed' in value['cleanupFailures']), 'invalidLayoutEvidence')
        if any(not item['verified'] for item in checkpoints) or any(item['exitCode'] != 0 for item in commands):
            require('failure' in value, 'invalidLayoutEvidence')
        if 'sdk' in value:
            sdk = value['sdk']
            require(isinstance(sdk, dict) and set(sdk) == {'frameworkVersion', 'frameworkRevision',
                    'dartSdkVersion', 'archiveSha256'} and all(sdk[key] == manifest['sdk'][key]
                    for key in ('frameworkVersion', 'frameworkRevision', 'dartSdkVersion'))
                    and isinstance(sdk['archiveSha256'], str) and re.fullmatch(r'[0-9a-f]{64}', sdk['archiveSha256']),
                    'invalidLayoutEvidence')
        if 'fontSha256' in value:
            require(isinstance(value['fontSha256'], list) and len(value['fontSha256']) == 3
                    and all(isinstance(item, str) and re.fullmatch(r'[0-9a-f]{64}', item)
                            for item in value['fontSha256']), 'invalidLayoutEvidence')
        if 'caseEvidenceFailure' in value:
            require(value['caseEvidenceFailure'] == 'invalidPartialMeasurements', 'invalidLayoutEvidence')
        if value['passed']:
            require('failure' not in value and not value['inputEvidenceFailures']
                    and not value['cleanupFailures'] and all(cleanup.values())
                    and workflow['observationEnabled'] is False and len(commands) == 5
                    and all(command['exitCode'] == 0 and command['cleaned'] for command in commands)
                    and [item['stage'] for item in checkpoints] == ['beforeCopy', 'afterPubGet', 'afterTests', 'afterRemoval']
                    and all(item['verified'] for item in checkpoints) and len(cases) == len(CASES),
                    'invalidLayoutEvidence')
            for case in cases:
                validate_case(case)
    require(isinstance(value['inputEvidenceFailures'], list), 'invalidLayoutEvidence')
    if 'failure' in value:
        failure = value['failure']
        require(isinstance(failure, dict) and set(failure) == {'stage', 'code'}
                and failure['stage'] in ('context', 'inputs', 'sdk', 'copy', 'pubGet', 'format',
                                         'analyze', 'tests', 'complete', 'finalInputs')
                and isinstance(failure['code'], str) and failure['code'] in FAILURE_CODES
                and value['passed'] is False, 'invalidLayoutEvidence')
    return value


def write_exclusive(path: Path, value: Any) -> None:
    validate_layout_result(value)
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
            observationAttempted=False, observationSeconds=0, inputEvidenceVersion=1,
            dependencyPreparationVersion=1,
            inputEvidenceFailures=[], checkpoints=[],
            failure=dict(stage='context', code=safe_failure_code(error))), 1
    write_exclusive(output, result)
    print(json.dumps(dict(passed=result['passed'], evidenceRole='layoutOnly', exitCode=code)))
    return code


if __name__ == '__main__':
    sys.exit(main())
