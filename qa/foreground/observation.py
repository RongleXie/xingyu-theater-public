"""Measure saved playback progress for a single verified foreground process."""
import math
import time
from typing import Any, cast


DURATION = 1800
MAX_GAP = 3.0
METRICS = ('workingSet', 'privateBytes', 'handles', 'gdi', 'user')


class ObservationError(RuntimeError):
    """Carry a closed failure code and all completed sample summaries."""

    def __init__(self, code, partial):
        super().__init__(code)
        self.code = code
        self.partial = partial


def _positive(value):
    return type(value) is int and value > 0


def _finite(value):
    return type(value) in (int, float) and math.isfinite(value)


def _include(periods, elapsed, metrics):
    start = int(elapsed // 300) * 300
    if not periods or periods[-1]['startSecond'] != start:
        periods.append(dict(startSecond=start, samples=0, **{
            key: dict(first=v, last=v, minimum=v, peak=v)
            for key, v in metrics.items()}))
    group = periods[-1]
    group['samples'] += 1
    for key, value in metrics.items():
        item = group[key]
        item['last'] = value
        item['minimum'] = min(item['minimum'], value)
        item['peak'] = max(item['peak'], value)


def observe(pid, owner, checkpoint, read_progress, require_foreground,
            read_metrics, rewind, record, *, clock=time.monotonic, sleep=time.sleep):
    """Observe once. The caller verifies identity, starts playback and owns exit."""
    result: dict[str, Any] = dict(pid=pid if _positive(pid) else None, owner=owner if _positive(owner) else None,
                  durationRequested=DURATION, observationComplete=False,
                  observedSeconds=0.0, sampleCount=0, rewinds=0, periods=[],
                  lastProgress=checkpoint if _positive(checkpoint) else None,
                  pendingRewindAtClose=False)

    def require(ok, code):
        if not ok:
            raise ObservationError(code, result)

    def call(code, callback, *args, **kwargs):
        try:
            return callback(*args, **kwargs)
        except Exception:
            # Native and file exceptions may contain machine-specific text.
            raise ObservationError(code, result) from None

    def foreground():
        code = 'foregroundObservationInterrupted'
        require(call(code, require_foreground) is not False, code)

    def event(kind, **fields):
        code = 'eventWriteFailed'
        require(call(code, record, kind, **fields) is not False, code)

    last_tick = None

    def now():
        nonlocal last_tick
        value = call('clockReadFailed', clock)
        require(_finite(value), 'invalidClock')
        require(last_tick is None or value >= last_tick, 'clockRegressed')
        last_tick = value
        return value

    def elapsed():
        value = now() - origin
        require(value - previous <= MAX_GAP, 'samplingGapExceeded')
        # A change first sampled after the deadline cannot cure a prior stall.
        require(value - last_change <= 27, 'noReliableProgressOver27Seconds')
        return value

    require(all(_positive(v) for v in (pid, owner, checkpoint)), 'invalidInitialCheckpoint')
    foreground()
    event('begin', pid=pid, owner=owner, secondsRequired=DURATION,
          persistedProgressSeconds=checkpoint)
    origin = now()
    previous = last_change = 0.0
    last_rewind = -10.0
    advanced = rewound = False

    while True:
        foreground()
        before = elapsed()
        require(not result['sampleCount'] or before > previous, 'clockDidNotAdvance')
        if before >= DURATION:
            break
        reading = call('progressReadFailed', read_progress)
        require(type(reading) is tuple and len(reading) == 2, 'invalidProgressReading')
        saved_owner, current = cast(tuple[int, int], reading)
        require(_positive(saved_owner) and saved_owner == owner, 'progressOwnerChanged')
        require(_positive(current), 'unexpectedCompletionOrLostProgress')
        raw = call('resourceReadFailed', read_metrics)
        require(type(raw) is dict and all(_positive(raw.get(k)) for k in METRICS),
                'invalidResourceSample')
        metrics = {k: raw[k] for k in METRICS}
        foreground()
        elapsed()
        if current < result['lastProgress']:
            require(result['pendingRewindAtClose'], 'unrequestedProgressRegression')

        # Classify by the start of the read, even if it spans a period boundary.
        timestamp = round(before, 6)
        event('sample', pid=pid, seconds=timestamp, persistedProgressSeconds=current,
              owner=owner, foreground=True, **metrics)
        previous = before
        result['observedSeconds'] = timestamp
        if current != result['lastProgress']:
            if current < result['lastProgress']:
                result['pendingRewindAtClose'] = False
                rewound = True
            else:
                advanced = True
            last_change = before
            result['lastProgress'] = current
        result['sampleCount'] += 1
        _include(result['periods'], timestamp, metrics)

        if current >= 15 and before - last_rewind > 8:
            foreground()
            # The read and log can take time. Space commands from the actual request.
            last_rewind = elapsed()
            require(call('rewindInputFailed', rewind) is not False, 'rewindInputFailed')
            result['rewinds'] += 1
            result['pendingRewindAtClose'] = True
            event('rewind', pid=pid, seconds=timestamp,
                  beforePersistedProgressSeconds=current, count=result['rewinds'])
            foreground()
        if result['sampleCount'] % 60 == 0:
            event('minute', pid=pid, seconds=timestamp, persistedProgressSeconds=current,
                  rewinds=result['rewinds'], **metrics)
        call('samplingWaitFailed', sleep, 1)

    result['observedSeconds'] = round(before, 6)
    # This short fixture requires actual persisted changes in both directions.
    require(advanced and rewound, 'missingProgressOrRewind')
    event('observed', pid=pid, seconds=result['observedSeconds'],
          samples=result['sampleCount'], rewinds=result['rewinds'])
    result['observationComplete'] = True
    return result


def validate_exit(result, exit_code, owner, seconds, *, normal_close_requested, terminated):
    """Accept only a completed interval followed by a verified normal exit."""
    duration = result.get('observedSeconds')
    if (result.get('observationComplete') is not True or not _finite(duration) or
            result.get('durationRequested') != DURATION or
            duration < DURATION or not _positive(result.get('sampleCount')) or
            not _positive(result.get('pid')) or not _positive(result.get('lastProgress')) or
            not _positive(result.get('owner')) or type(result.get('pendingRewindAtClose')) is not bool):
        raise ObservationError('observationIncomplete', result)
    if (normal_close_requested is not True or terminated is not False or
            type(exit_code) is not int or exit_code != 0):
        raise ObservationError('playerDidNotExitNormally', result)
    if not _positive(owner) or owner != result['owner']:
        raise ObservationError('finalProgressOwnerChanged', result)
    if (not _positive(seconds) or
            (seconds < result['lastProgress'] and not result['pendingRewindAtClose'])):
        raise ObservationError('finalProgressNotPreserved', result)
    return dict(result, exitCode=exit_code, normalCloseRequested=True,
                terminated=False, finalPersistedProgressSeconds=seconds)
