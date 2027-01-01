"""Deterministic tests of the observation rules with no system or UI access."""
import json
import unittest
from typing import Any

from observation import DURATION, METRICS, ObservationError, observe, validate_exit


class Fixture:
    def __init__(self):
        self.t = 0
        self.position = 5
        self.foreground = True
        self.events = []
        self.requests = []

    def wait(self, seconds):
        self.t += seconds
        self.position += 1

    def check(self):
        if not self.foreground:
            raise RuntimeError('test-only native detail')

    def rewind(self):
        self.requests.append(self.t)
        self.position -= 10

    def record(self, kind, **fields):
        self.events.append((kind, fields))

    def run(self, **changes: Any) -> dict[str, Any]:
        args = dict(pid=42, owner=1, checkpoint=5, read_progress=lambda: (1, self.position),
                    require_foreground=self.check, read_metrics=lambda: {k: int(self.t) + 1 for k in METRICS},
                    rewind=self.rewind, record=self.record, clock=lambda: self.t, sleep=self.wait)
        return observe(**dict(args, **changes))


def finish(result, code: Any = 0, owner: Any = 1, seconds: Any = 9,
           requested: Any = True, terminated: Any = False):
    return validate_exit(result, code, owner, seconds,
                         normal_close_requested=requested, terminated=terminated)


class ObservationTests(unittest.TestCase):
    def test_full_simulated_interval_and_exit(self):
        f = Fixture()
        result = f.run()
        self.assertEqual(result['observedSeconds'], 1800)
        self.assertEqual(result['sampleCount'], 1800)
        self.assertEqual([p['samples'] for p in result['periods']], [300] * 6)
        self.assertEqual([p['startSecond'] for p in result['periods']], list(range(0, 1800, 300)))
        self.assertEqual(result['periods'][0]['handles'], dict(first=1, last=300, minimum=1, peak=300))
        self.assertEqual(f.events[0], ('begin', dict(pid=42, owner=1, secondsRequired=1800,
                                                    persistedProgressSeconds=5)))
        self.assertEqual(f.events[-1], ('observed', dict(pid=42, seconds=1800, samples=1800,
                                                        rewinds=len(f.requests))))
        self.assertEqual(result['rewinds'], len(f.requests))
        self.assertEqual(f.requests[0], 10)
        self.assertTrue(all(b - a > 8 for a, b in zip(f.requests, f.requests[1:])))
        self.assertEqual(sum(k == 'minute' for k, _ in f.events), 30)
        self.assertTrue(all(row['foreground'] and row['pid'] == 42 and row['owner'] == 1
                            for kind, row in f.events if kind == 'sample'))
        checked = finish(result, seconds=f.position)
        self.assertEqual(checked['finalPersistedProgressSeconds'], f.position)

    def test_preparation_excluded_and_elapsed_not_derived_from_samples(self):
        f = Fixture()

        def record(kind, **fields):
            if kind == 'begin':
                f.t += 2000
            f.record(kind, **fields)

        result = f.run(record=record, sleep=lambda delay: f.wait(delay + 0.25))
        self.assertEqual(f.t, 3800)
        self.assertEqual(result['observedSeconds'], DURATION)
        self.assertEqual(result['sampleCount'], 1440)

    def test_stall_rejected_even_when_next_read_would_show_change(self):
        for change in (False, True):
            f = Fixture()
            with self.assertRaisesRegex(ObservationError, 'noReliableProgress'):
                f.run(read_progress=lambda: (1, 6 if change and f.t >= 28 else 5))
            self.assertEqual(f.t, 28)
            self.assertNotIn('observed', [k for k, _ in f.events])

    def test_rewind_requests_do_not_count_as_progress(self):
        f = Fixture()
        with self.assertRaisesRegex(ObservationError, 'noReliableProgress'):
            f.run(checkpoint=15, read_progress=lambda: (1, 15))
        self.assertEqual(f.requests, [0, 9, 18, 27])

    def test_unobserved_rewinds_cannot_complete_the_short_fixture(self):
        f = Fixture()
        with self.assertRaisesRegex(ObservationError, 'missingProgressOrRewind') as error:
            f.run(rewind=lambda: None)
        self.assertGreater(error.exception.partial['rewinds'], 0)
        self.assertFalse(error.exception.partial['observationComplete'])
        self.assertNotIn('observed', [kind for kind, _ in f.events])

    def test_input_spacing_includes_read_delays(self):
        f = Fixture()

        def read():
            if f.t == 0:
                f.t += 1.25
            return 1, 15

        with self.assertRaisesRegex(ObservationError, 'noReliableProgress'):
            f.run(checkpoint=15, read_progress=read)
        self.assertTrue(all(b - a > 8 for a, b in zip(f.requests, f.requests[1:])))

    def test_loss_after_rewind_preserves_last_request(self):
        f = Fixture()

        def lose():
            f.foreground = False

        with self.assertRaisesRegex(ObservationError, 'foreground') as error:
            f.run(rewind=lose)
        self.assertEqual(error.exception.partial['rewinds'], 1)
        self.assertEqual(error.exception.partial['sampleCount'], 11)
        self.assertEqual(f.events[-1][0], 'rewind')
        self.assertNotIn('test-only', str(error.exception))

    def test_only_one_regression_per_request(self):
        f = Fixture()
        with self.assertRaisesRegex(ObservationError, 'unrequestedProgress') as error:
            f.run(read_progress=lambda: (1, 4 if f.t == 12 else f.position))
        self.assertEqual(error.exception.partial['rewinds'], 1)
        self.assertFalse(error.exception.partial['pendingRewindAtClose'])

    def test_fail_closed_on_bad_inputs_and_callbacks(self):
        cases = [
            ('invalidInitial', dict(pid=False)),
            ('invalidInitial', dict(checkpoint='test-only input')),
            ('invalidProgressReading', dict(read_progress=lambda: 5)),
            ('progressOwnerChanged', dict(read_progress=lambda: (2, 5))),
            ('progressOwnerChanged', dict(read_progress=lambda: (True, 5))),
            ('unexpectedCompletion', dict(read_progress=lambda: (1, 0))),
            ('unexpectedCompletion', dict(read_progress=lambda: (1, True))),
            ('unrequestedProgress', dict(read_progress=lambda: (1, 4))),
            ('foregroundObservation', dict(require_foreground=lambda: False)),
            ('invalidResource', dict(read_metrics=lambda: {})),
            ('invalidResource', dict(read_metrics=lambda: dict.fromkeys(METRICS, 0))),
            ('invalidResource', dict(read_metrics=lambda: {k: -1 for k in METRICS})),
            ('invalidResource', dict(read_metrics=lambda: {k: False for k in METRICS})),
            ('progressReadFailed', dict(read_progress=lambda: 1 / 0)),
            ('resourceReadFailed', dict(read_metrics=lambda: 1 / 0)),
            ('rewindInputFailed', dict(rewind=lambda: False)),
            ('samplingWaitFailed', dict(sleep=lambda _: 1 / 0)),
            ('clockDidNotAdvance', dict(sleep=lambda _: None)),
            ('invalidClock', dict(clock=lambda: float('nan'))),
            ('clockRegressed', dict(clock=iter([1, 0]).__next__)),
        ]
        for code, args in cases:
            with self.subTest(code=code):
                with self.assertRaisesRegex(ObservationError, code) as error:
                    Fixture().run(**args)
                self.assertFalse(error.exception.partial['observationComplete'])
                self.assertNotIn('test-only', json.dumps(error.exception.partial))

    def test_skips_unapproved_metrics(self):
        f = Fixture()
        metrics: dict[str, Any] = dict.fromkeys(METRICS, 1)
        result = f.run(read_metrics=lambda: dict(metrics, extra='test-only value'))
        self.assertNotIn('test-only', json.dumps([result, f.events]))

    def test_gap_in_sleep_or_read_cannot_complete_interval(self):
        f = Fixture()
        with self.assertRaisesRegex(ObservationError, 'samplingGap'):
            f.run(sleep=lambda _: f.wait(1800))
        self.assertNotIn('observed', [kind for kind, _ in f.events])
        f = Fixture()

        def read():
            f.wait(3.001)
            return 1, 6

        with self.assertRaisesRegex(ObservationError, 'samplingGap'):
            f.run(read_progress=read)

    def test_partial_periods_and_interruption_survive_normal_exit(self):
        f = Fixture()

        def wait(seconds):
            f.wait(seconds)
            f.foreground = f.t < 302

        with self.assertRaisesRegex(ObservationError, 'foreground') as error:
            f.run(sleep=wait)
        partial = error.exception.partial
        self.assertEqual([p['samples'] for p in partial['periods']], [300, 2])
        with self.assertRaisesRegex(ObservationError, 'observationIncomplete'):
            finish(partial, seconds=f.position)

    def test_final_event_write_required_even_after_full_elapsed_time(self):
        f = Fixture()
        with self.assertRaisesRegex(ObservationError, 'eventWriteFailed') as error:
            f.run(record=lambda kind, **fields: kind != 'observed')
        self.assertEqual(error.exception.partial['observedSeconds'], DURATION)
        with self.assertRaisesRegex(ObservationError, 'observationIncomplete'):
            finish(error.exception.partial, seconds=f.position)

    def test_exit_failures_and_pending_rewind(self):
        result = Fixture().run()
        self.assertFalse(result['pendingRewindAtClose'])
        last = result['lastProgress']
        for bad in (1799.99, float('nan'), float('inf'), None):
            with self.assertRaisesRegex(ObservationError, 'observationIncomplete'):
                finish(dict(result, observedSeconds=bad), seconds=last)
        for args in (dict(code=1), dict(code=False), dict(owner=2), dict(owner=True),
                     dict(seconds=last - 1), dict(seconds=0), dict(requested=False),
                     dict(terminated=True)):
            with self.subTest(args=args):
                with self.assertRaises(ObservationError):
                    finish(result, **dict({'seconds': last}, **args))
        f = Fixture()
        f.position = 6
        pending = f.run(checkpoint=6)
        self.assertTrue(pending['pendingRewindAtClose'])
        self.assertEqual(finish(pending, seconds=f.position)['finalPersistedProgressSeconds'], f.position)


if __name__ == '__main__':
    unittest.main()
