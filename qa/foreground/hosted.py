"""One isolated foreground observation of an immutable Windows release."""
import contextlib
import hashlib
import io
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import sys
import time
from typing import Any
from zipfile import ZipFile

import desktop_probe
import observation


REPO = 'RongleXie/xingyu-theater-public'
REPO_ID = 1498903163
COMMIT = 'bd348b8c93d49ccfc9d29208efe439d2a2d5dfbe'
RUN, ATTEMPT, ARTIFACT = '52732801688', '1', '18231999534'
CANDIDATE = dict(repository=REPO, commit=COMMIT, run=RUN, runAttempt=ATTEMPT,
                 artifactId=ARTIFACT)
ARCHIVE_SHA = 'd892928483984f1e259c7820a2fed1ee551123d89da94cd06a1932ad39143afd'
ARCHIVE_SIZE = 35644820
MANIFEST_SHA = 'd1b5d4730da7f90adfceb2ea1f1865ab8ee23d8f066efaa0e36d379f0476311f'
MANIFEST = 'release-manifest.json'
EXE = 'xingyu.exe'
DIAGNOSTIC_EVIDENCE_VERSION = 1


class Refused(RuntimeError):
    pass


class ProgressReadError(Refused):
    def __init__(self, code, phase, outcome):
        super().__init__(code)
        self.phase, self.outcome = phase, outcome


def require(condition, code):
    if not condition:
        raise Refused(code)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_json(path, data):
    with path.open('x', encoding='utf-8') as target:
        json.dump(data, target, indent=2, allow_nan=False)
        target.write('\n')


def hosted_context(env):
    required = dict(GITHUB_ACTIONS='true', GITHUB_EVENT_NAME='push',
                    GITHUB_REPOSITORY=REPO, GITHUB_REPOSITORY_ID=str(REPO_ID),
                    GITHUB_REF='refs/heads/qa/v6-foreground-12-31',
                    FOREGROUND_RUNNER='github-hosted', RUNNER_OS='Windows', RUNNER_ARCH='X64')
    require(all(env.get(k) == v for k, v in required.items()), 'hostedRunnerRequired')
    require(re.fullmatch('[0-9a-f]{40}', env.get('GITHUB_SHA', '')) and all(
        re.fullmatch('[1-9][0-9]{0,19}', env.get(k, ''))
        for k in ('GITHUB_RUN_ID', 'GITHUB_RUN_ATTEMPT')), 'workflowBindingInvalid')
    return dict(commit=env['GITHUB_SHA'], run=env['GITHUB_RUN_ID'],
                runAttempt=env['GITHUB_RUN_ATTEMPT'])


def check_metadata(run, artifact):
    require(run['id'] == int(RUN) and type(run['run_attempt']) is int and
            run['run_attempt'] == int(ATTEMPT) and run['head_sha'] == COMMIT and
            run['status'] == 'completed' and run['conclusion'] == 'success' and
            all(run[k]['full_name'] == REPO for k in ('repository', 'head_repository')),
            'candidateRunMismatch')
    source = artifact['workflow_run']
    require(artifact['id'] == int(ARTIFACT) and artifact['expired'] is False and
            artifact['name'] == 'windows-x64' and artifact['size_in_bytes'] == ARCHIVE_SIZE and
            artifact['digest'] == 'sha256:' + ARCHIVE_SHA and source['id'] == int(RUN) and
            source['head_sha'] == COMMIT and source['head_branch'] == 'feat/v6-public-12-30' and
            source['head_repository_id'] == source['repository_id'] == REPO_ID,
            'candidateArtifactMismatch')


def verify_zip(archive):
    require(archive.stat().st_size == ARCHIVE_SIZE and digest(archive) == ARCHIVE_SHA,
            'downloadDigestMismatch')


def download(root, workflow):
    # Keep the step-scoped GitHub credential away from the observation process.
    def api(path, stream=subprocess.PIPE, *, timeout=30):
        return subprocess.run(['gh', 'api', f'repos/{REPO}/actions/{path}'],
                              stdout=stream, stderr=subprocess.DEVNULL,
                              stdin=subprocess.DEVNULL, check=True, timeout=timeout).stdout

    run = json.loads(api(f'runs/{RUN}/attempts/{ATTEMPT}'))
    artifact = json.loads(api(f'artifacts/{ARTIFACT}'))
    check_metadata(run, artifact)
    archive = root / 'candidate.zip'
    with archive.open('xb') as output:
        api(f'artifacts/{ARTIFACT}/zip', output, timeout=600)
    verify_zip(archive)
    write_json(root / 'verified.json', dict(candidate=CANDIDATE, workflow=workflow,
                                             archiveSha256=ARCHIVE_SHA))


def unpack(archive, folder):
    verify_zip(archive)
    with ZipFile(archive) as package:
        # Extract only the fixed manifest and its exact inventory, into a new folder.
        payload = package.read(MANIFEST)
        require(hashlib.sha256(payload).hexdigest() == MANIFEST_SHA, 'manifestMismatch')
        names = [MANIFEST, *json.loads(payload)['sha256']]
        require(sorted(package.namelist()) == sorted(names), 'archiveInventoryMismatch')
        folder.mkdir()
        for name in names:
            target = folder / name
            require(target.resolve().is_relative_to(folder.resolve()) and
                    '\\' not in name and ':' not in name, 'invalidPackagePath')
            target.parent.mkdir(parents=True, exist_ok=True)
            with target.open('xb') as output:
                output.write(package.read(name))


def package_info(folder):
    from verify_delivery import verify_manifest, verify_pe

    require(__debug__ and digest(folder / MANIFEST) == MANIFEST_SHA, 'manifestMismatch')
    manifest = verify_manifest(folder, 'windows', COMMIT, RUN, ATTEMPT)
    paths = {item.relative_to(folder).as_posix() for item in folder.rglob('*') if item.is_file()}
    require(paths == {MANIFEST, *manifest['sha256']}, 'packageInventoryMismatch')
    machines = verify_pe(folder, manifest)
    require(machines.get(EXE) == 0x8664, 'wrongExecutable')
    return dict(buildIdentity=manifest['buildIdentity'], buildInfoSha256=manifest['buildInfoSha256'],
                manifestSha256=MANIFEST_SHA, executableSha256=manifest['sha256'][EXE],
                files=len(paths), x64Images=len(machines))


def confirm_diagnostic(summary, pid):
    flags = ('diagnosticReviewed', 'returnedToLocalHome', 'foregroundAfterReview')
    require(set(summary) == {'pid', 'width', 'height', 'diagnosticSha256', *flags} and
            all(summary[k] is True for k in flags) and summary['pid'] == pid and
            (summary['width'], summary['height']) == (1264, 681) and
            re.fullmatch('[a-f0-9]{64}', summary['diagnosticSha256']), 'diagnosticIncomplete')
    return summary


def initial_check(qa, window, process, profile, record):
    # Use the shipping check intact. Observe its waits and guard both sides of each key.
    old_time, old_post = qa.time, qa.post
    sequence = 0

    class GuardedTime:
        monotonic = staticmethod(time.monotonic)

        @staticmethod
        def sleep(seconds):
            deadline = time.monotonic() + seconds
            while True:
                window.require_foreground()
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    return
                time.sleep(min(remaining, .1))

    def post(view, target, message, key, flags):
        nonlocal sequence
        require(target is process and view == window.view and sequence < 4 and
                message == 0x100 + sequence % 2 and key == 13, 'unexpectedInitialInput')
        window.require_foreground()
        old_post(view, target, message, key, flags)
        sequence += 1
        record('initialInput', pid=process.pid, index=sequence, keyDown=message == 0x100)
        window.require_foreground()

    window.require_foreground()
    qa.time, qa.post = GuardedTime, post
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            result = qa.check(process, profile)
    finally:
        qa.time, qa.post = old_time, old_post
    window.require_foreground()
    require(sequence == 4, 'incompleteInitialInput')
    return result


class Progress:
    def __init__(self, qa, profile, *, record=None, pid=None):
        self.qa = qa
        self.profile = profile
        self.path = None
        self.record, self.pid = record, pid
        self.last_read = dict(attempted=False, phase='notAttempted', outcome='notRead')

    def read(self):
        phase = 'locate'
        try:
            selected = self.qa.library_file(self.profile)
            phase = 'path'
            path = selected.resolve(strict=True)
            require(path.is_relative_to(self.profile.resolve()) and self.path in (None, path),
                    'changedLibrary')
            self.path = path
            phase = 'bytes'
            raw = path.read_bytes()
            phase = 'decode'
            saved = json.loads(raw)
            phase = 'structure'
            require(type(saved) is dict and 'version' in saved, 'invalidLibraryStructure')
            phase = 'version'
            require(type(saved['version']) is int and saved['version'] == 2, 'invalidLibraryVersion')
            phase = 'structure'
            require(type(saved.get('progressSessionOwners')) is dict and type(saved.get('progress')) is dict,
                    'invalidLibraryStructure')
            phase = 'progress'
            owners: Any = saved['progressSessionOwners']
            progress: Any = saved['progress']
            require('lantern-1' in owners and 'lantern-1' in progress, 'missingSavedProgress')
            owner, seconds = owners['lantern-1'], progress['lantern-1']
            if type(owner) is not int or type(seconds) is not int:
                raise ProgressReadError('missingSavedProgress', phase, 'progressTypeInvalid')
            self.sha256 = hashlib.sha256(raw).hexdigest()
            self.last_read = dict(attempted=True, phase='progress', outcome='accepted')
            return owner, seconds
        except Exception as error:
            outcome, code = 'operationFailed', 'libraryOperationFailed'
            if isinstance(error, ProgressReadError):
                outcome, code = error.outcome, str(error)
            elif isinstance(error, FileNotFoundError):
                outcome, code = 'notFound', 'libraryNotFound'
            elif isinstance(error, PermissionError):
                outcome, code = 'permissionDenied', 'libraryPermissionDenied'
            elif isinstance(error, OSError):
                outcome, code = 'ioFailed', 'libraryIoFailed'
            elif isinstance(error, UnicodeError):
                outcome, code = 'invalidEncoding', 'invalidLibraryEncoding'
            elif isinstance(error, json.JSONDecodeError):
                outcome, code = 'invalidJson', 'invalidLibraryJson'
            elif isinstance(error, Refused):
                categories = dict(changedLibrary='pathChanged', invalidLibraryStructure='invalidStructure',
                                  invalidLibraryVersion='invalidVersion', missingSavedProgress='progressMissing')
                if str(error) in categories:
                    outcome, code = categories[str(error)], str(error)
            if phase == 'locate':
                code = dict(notFound='profileSelectionNotFound', permissionDenied='profileSelectionPermissionDenied',
                            ioFailed='profileSelectionIoFailed', invalidEncoding='invalidProfileSelectionEncoding',
                            invalidJson='invalidProfileSelectionJson').get(outcome, 'profileSelectionOperationFailed')
            self.last_read = dict(attempted=True, phase=phase, outcome=outcome)
            try:
                if self.record is not None:
                    self.record('progressRead', pid=self.pid, phase=phase, outcome=outcome)
            except Exception:
                # The original read failure stays first even if its evidence cannot be written.
                pass
            raise ProgressReadError(code, phase, outcome) from None


class Evidence:
    def __init__(self, folder, workflow):
        folder.mkdir()
        self.folder = folder
        self.started = time.monotonic()
        self.sequence = 0
        self.log = (folder / 'observation.jsonl').open('x', encoding='utf-8', buffering=1)
        session = secrets.token_hex(16)
        self.result: dict[str, Any] = dict(schemaVersion=1, qaProtocolVersion=2,
                           displayReadVersion=desktop_probe.DISPLAY_READ_VERSION,
                           diagnosticEvidenceVersion=DIAGNOSTIC_EVIDENCE_VERSION, workflow=workflow, candidate=CANDIDATE,
                           session=session, failures=[], observedSeconds=0, sampleCount=0,
                           runtimeIdentityVerified=False, observationComplete=False,
                           normalCloseRequested=False, terminated=False,
                           progressMeasurement='persistedProgressSeconds')
        self.record('hosted', qaProtocolVersion=2, displayReadVersion=desktop_probe.DISPLAY_READ_VERSION,
                    diagnosticEvidenceVersion=DIAGNOSTIC_EVIDENCE_VERSION,
                    candidate=CANDIDATE, workflow=workflow, session=session)

    def record(self, kind, **fields):
        self.sequence += 1
        if kind == 'begin':
            fields.update(runtimeIdentityVerified=self.result['runtimeIdentityVerified'],
                          candidate=CANDIDATE, buildInfoSha256=self.result['package']['buildInfoSha256'])
        row = dict(schemaVersion=1, kind=kind, seq=self.sequence,
                   elapsed=round(time.monotonic() - self.started, 6), **fields)
        try:
            self.log.write(json.dumps(row, allow_nan=False) + '\n')
        except Exception:
            self._write_failed()
            raise
        if kind in ('minute', 'begin', 'failure', 'observed', 'result'):
            print(json.dumps(row), flush=True)

    def fail(self, stage, error):
        code = 'operationFailed'
        if isinstance(error, (Refused, desktop_probe.DesktopUnavailable)):
            code = str(error)
        elif isinstance(error, observation.ObservationError):
            code = error.code
        elif type(error).__module__ == 'window' and type(error).__name__ == 'WindowError':
            code = error.code
        if not isinstance(code, str) or not re.fullmatch('[a-zA-Z][a-zA-Z0-9]{0,79}', code):
            code = 'operationFailed'
        failure = dict(stage=stage, code=code)
        self.result['failures'].append(failure)
        try:
            self.record('failure', **failure)
        except Exception:
            self._write_failed()
        if self.result.get('evidenceWriteFailed'):
            failure = dict(stage='evidence', code='recordWriteFailed')
            if failure not in self.result['failures']:
                self.result['failures'].append(failure)

    def _write_failed(self):
        self.result['evidenceWriteFailed'] = True

    def finish(self):
        data = self.result
        if data.get('evidenceWriteFailed'):
            failure = dict(stage='evidence', code='recordWriteFailed')
            if failure not in data['failures']:
                data['failures'].append(failure)
        passed = (not data['failures'] and data['observationComplete'] and
                  data['runtimeIdentityVerified'] and data['normalCloseRequested'] and
                  data.get('exitValidated') is True and data.get('packageRechecked') is True
                  and data.get('displayPreparation', {}).get('restored') is True)
        data.update(passed=passed, failure=next(iter(data['failures']), None))
        try:
            self.record('result', passed=passed, failure=data['failure'],
                        observedSeconds=data['observedSeconds'], sampleCount=data['sampleCount'])
        except Exception:
            self._write_failed()
            failure = dict(stage='evidence', code='recordWriteFailed')
            if failure not in data['failures']:
                data['failures'].append(failure)
            passed = False
            data.update(passed=False, failure=next(iter(data['failures']), None))
        finally:
            self.log.close()
        data['observationSha256'] = digest(self.folder / 'observation.jsonl')
        write_json(self.folder / 'result.json', data)
        return 0 if passed else 1


def close_and_read(qa, process, window, progress, evidence):
    data = evidence.result
    try:
        require(process.poll() is None, 'playerExitedBeforeClose')
        if window is None:
            # Initialization failed. Close only a single window owned by this child.
            windows = qa.windows(process)
            require(len(windows) == 1, 'closeWindowUnavailable')
            qa.post(windows[0], process, 0x10)
        else:
            require(window.close() is not False, 'closeRequestFailed')
        data['normalCloseRequested'] = True
        process.wait(timeout=15)
    except Exception as error:
        evidence.fail('close', error)
    checkpoint = dict(pid=process.pid, attempted=False, phase='notAttempted', outcome='notExited',
                      owner=None, persistedProgressSeconds=None, librarySha256=None)
    data['exitCode'] = None
    try:
        data['exitCode'] = process.poll()
        require(type(data['exitCode']) is int, 'playerStillRunning')
        try:
            owner, seconds = progress.read()
        finally:
            checkpoint.update(progress.last_read)
        data.update(finalOwner=owner, finalPersistedProgressSeconds=seconds,
                    finalLibrarySha256=progress.sha256)
        checkpoint.update(owner=owner, persistedProgressSeconds=seconds, librarySha256=progress.sha256)
        if data['observationComplete']:
            data.update(observation.validate_exit(
                data, data['exitCode'], owner, seconds,
                normal_close_requested=data['normalCloseRequested'], terminated=data['terminated']))
            data['exitValidated'] = True
    except Exception as error:
        evidence.fail('exitRead', error)
    try:
        evidence.record('checkpointRead', **checkpoint)
    except Exception:
        evidence.fail('checkpointEvidence', Refused('checkpointRecordFailed'))
    try:
        evidence.record('exit', pid=process.pid, **{key: data.get(key) for key in (
            'normalCloseRequested', 'exitCode', 'terminated', 'finalOwner',
            'finalPersistedProgressSeconds', 'finalLibrarySha256', 'exitValidated')})
    except Exception:
        evidence.fail('exitEvidence', Refused('exitRecordFailed'))


def exercise(qa, make_window, process, exe, profile, evidence):
    data = evidence.result
    data['pid'] = process.pid
    package = data['package']
    window = None
    progress = Progress(qa, profile, record=evidence.record, pid=process.pid)
    stage = 'launchEvidence'
    try:
        evidence.record('launched', pid=process.pid, executableSha256=package['executableSha256'])
        stage = 'window'
        window = make_window(qa, process, exe, record=evidence.record)
        stage = 'diagnostic'
        review = confirm_diagnostic(window.verify_diagnostic(package['buildIdentity']), process.pid)
        window.require_foreground()
        data.update(runtimeIdentityVerified=True, diagnostic=review)
        evidence.record('runtimeIdentity', **review, buildInfoSha256=package['buildInfoSha256'])
        stage = 'initialPlayback'
        owner, checkpoint = initial_check(qa, window, process, profile, evidence.record)
        stage = 'observation'
        data.update(observation.observe(process.pid, owner, checkpoint, progress.read,
                                        window.require_foreground, window.metrics,
                                        window.rewind, evidence.record))
        window.require_foreground()
    except Exception as error:
        if isinstance(error, observation.ObservationError):
            data.update(error.partial)
        evidence.fail(stage, error)
    finally:
        close_and_read(qa, process, window, progress, evidence)


def child_environment(profile):
    keys = ('SYSTEMROOT', 'SYSTEMDRIVE', 'WINDIR', 'PATH', 'PATHEXT', 'PROGRAMDATA',
            'PROGRAMFILES', 'PROGRAMFILES(X86)', 'COMMONPROGRAMFILES', 'USERPROFILE',
            'PROCESSOR_ARCHITECTURE', 'NUMBER_OF_PROCESSORS', 'COMSPEC')
    env = {key: os.environ[key] for key in keys if key in os.environ}
    env.update({key: str(profile) for key in ('APPDATA', 'LOCALAPPDATA', 'TEMP', 'TMP')})
    return env


def run(root, evidence):
    require(os.name == 'nt' and hosted_context(os.environ) == evidence.result['workflow']
            and not os.getenv('GH_TOKEN') and not os.getenv('GITHUB_TOKEN'), 'invalidRunner')
    with (root / 'verified.json').open(encoding='utf-8') as receipt:
        require(json.load(receipt) == dict(candidate=CANDIDATE, workflow=evidence.result['workflow'],
                                           archiveSha256=ARCHIVE_SHA), 'transferMismatch')
    desktop = desktop_probe.require_interactive()
    evidence.result['desktop'] = desktop
    evidence.record('desktop', **desktop)
    folder, archive, profile = root / 'release', root / 'candidate.zip', root / 'profile'
    unpack(archive, folder)
    package = package_info(folder)
    evidence.result.update(package=package, archiveSha256=ARCHIVE_SHA)
    evidence.record('package', archiveSha256=ARCHIVE_SHA, **package)
    import check_release as qa
    from window import Window

    display = desktop_probe.DisplayPreparation(evidence.record)
    stage = 'displayPreparation'
    try:
        evidence.result['displayPreparation'] = display.prepare()
        stage = 'launch'
        exe = folder / EXE
        profile.mkdir()
        process = subprocess.Popen([str(exe), '--local'], cwd=folder, env=child_environment(profile),
                                   stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                   stderr=subprocess.DEVNULL)
        exercise(qa, Window, process, exe, profile, evidence)
    except Exception as error:
        evidence.fail(stage, error)
    finally:
        try:
            restored = display.restore()
            if restored is not None:
                evidence.result['displayPreparation'] = restored
        except Exception as error:
            evidence.fail('displayRestore', error)
    try:
        verify_zip(archive)
        after = package_info(folder)
        require(after == package, 'packageChanged')
        evidence.result['packageRechecked'] = True
        evidence.record('packageRecheck', archiveSha256=ARCHIVE_SHA, **after)
    except Exception as error:
        evidence.fail('packageRecheck', error)


def main(mode):
    require(mode in ('download', 'run') and os.name == 'nt' and __debug__, 'unsupportedMode')
    workflow = hosted_context(os.environ)
    workspace = Path(os.environ['GITHUB_WORKSPACE']).resolve(strict=True)
    require(Path(__file__).resolve() == workspace / 'qa/foreground/hosted.py', 'wrongCheckout')
    sys.path.insert(0, str(workspace / 'app/tool'))
    temp = Path(os.environ['RUNNER_TEMP']).resolve(strict=True)
    root = temp / 'foreground-candidate'
    output = temp / 'foreground-evidence'
    if mode == 'download':
        try:
            root.mkdir()
            download(root, workflow)
            return 0
        except Exception as error:
            evidence = Evidence(output, workflow)
            evidence.fail('download', error)
            return evidence.finish()
    evidence = Evidence(output, workflow)
    try:
        run(root, evidence)
    except Exception as error:
        evidence.fail('preparation', error)
    return evidence.finish()


if __name__ == '__main__':
    try:
        raise SystemExit(main(sys.argv[1]))
    except Exception:
        print('Foreground runner refused execution or could not persist evidence.', flush=True)
        raise SystemExit(1) from None
