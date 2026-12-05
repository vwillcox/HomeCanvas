"""Tests for the note taker: who said what, what it is told, what it says.

Run from the repository root:  python3 -m unittest deploy/test_meeting_recorder.py

No microphone and no models needed: voiceprints are made up, with numpy, as
points in space near one per person, and the recogniser and the finder are
stand-ins.
"""
import contextlib
import io
import json
import os
import queue
import sys
import tempfile
import unittest
import wave

import numpy

sys.path.insert(0, os.path.dirname(__file__))
import meeting_recorder as mr  # noqa: E402

DIM = 192


def voices(count, seed=0):
    """[count] people's voices: random directions, which in this many
    dimensions are all but perpendicular, so about 1 apart."""
    rng = numpy.random.default_rng(seed)
    return rng.normal(size=(count, DIM))


def heard(voice, rng, wobble=0.6):
    """A voiceprint of [voice] from one thing said: never quite the same
    twice. With the default wobble the same voice's are about 0.25 apart."""
    return voice + rng.normal(size=DIM) * wobble * numpy.linalg.norm(voice) / numpy.sqrt(DIM)


def meeting(order, seed=1, wobble=0.6, length=4.0):
    """Spans and voiceprints for things said by [order], one person's
    number each, a few seconds apiece with a pause between."""
    people = voices(max(order) + 1, seed)
    rng = numpy.random.default_rng(seed + 1000)
    spans, prints = [], []
    t = 0.0
    for who in order:
        spans.append((t, t + length))
        prints.append(heard(people[who], rng, wobble))
        t += length + 0.7
    return spans, prints


def told(run):
    """Everything said on standard output, as JSON, while [run] runs."""
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        run()
    return [json.loads(line) for line in out.getvalue().splitlines()]


class WhoSpoke(unittest.TestCase):
    def test_two_people_taking_turns(self):
        order = [0, 1, 0, 1, 1, 0, 1, 0, 0, 1]
        self.assertEqual(mr.who_spoke(*meeting(order)), order)

    def test_three_people(self):
        order = [0, 1, 2, 0, 2, 1, 1, 0, 2, 2, 0, 1]
        self.assertEqual(mr.who_spoke(*meeting(order)), order)

    def test_numbered_in_the_order_they_first_spoke(self):
        self.assertEqual(mr.who_spoke(*meeting([2, 0, 1, 2, 0])), [0, 1, 2, 0, 1])

    def test_one_person_talking_on_is_never_two(self):
        # A monologue, its voiceprints wobbling as much as one real voice's
        # did from one recording to the next: about 0.5 apart.
        for seed in range(5):
            spans, prints = meeting([0] * 30, seed=seed, wobble=1.0)
            self.assertEqual(mr.who_spoke(spans, prints), [0] * 30, seed)

    def test_how_many_can_be_said(self):
        order = [0, 1, 2, 0, 1, 2]
        # Fewer than there were: the most alike are put together.
        self.assertEqual(len(set(mr.who_spoke(*meeting(order), count=2))), 2)
        # More than it would have made of one voice.
        self.assertEqual(len(set(mr.who_spoke(*meeting([0] * 6), count=2))), 2)
        # More than there were things said: one each.
        self.assertEqual(mr.who_spoke(*meeting([0, 0]), count=5), [0, 1])

    def test_a_short_thing_said_goes_to_whoever_spoke_nearest(self):
        spans, prints = meeting([0, 1, 0, 1])
        # "Yes", 0.4 seconds, nearer the second speaker than the first, and
        # with a voiceprint like nobody's: it makes no person of its own.
        stranger = voices(1, seed=99)[0]
        a, b = spans[0][1], spans[1][0]
        spans.insert(1, (b - 0.25, b - 0.05))
        prints.insert(1, stranger)
        self.assertEqual(mr.who_spoke(spans, prints), [0, 1, 1, 0, 1])
        # And nearer the first, the first's.
        spans[1] = (a + 0.1, a + 0.5)
        self.assertEqual(mr.who_spoke(spans, prints), [0, 0, 1, 0, 1])

    def test_short_things_at_either_end(self):
        spans, prints = meeting([0, 1])
        spans = [(0.0, 0.5)] + [(s + 1, e + 1) for s, e in spans] + [(20.0, 20.3)]
        stranger = voices(2, seed=99)
        prints = [stranger[0]] + prints + [stranger[1]]
        self.assertEqual(mr.who_spoke(spans, prints), [0, 0, 1, 1])

    def test_a_middling_one_joins_the_voice_it_is_most_like(self):
        # A second and a half, between two things the second person said,
        # but in the first one's voice: long enough to tell by voice.
        people, rng = voices(2, seed=1), numpy.random.default_rng(5)
        spans = [(0.0, 4.0), (4.7, 8.7), (9.0, 10.5), (10.6, 14.6)]
        prints = [heard(people[w], rng) for w in (0, 1, 0, 1)]
        self.assertEqual(mr.who_spoke(spans, prints), [0, 1, 0, 1])

    def test_but_makes_no_new_voice(self):
        people, rng = voices(2, seed=1), numpy.random.default_rng(5)
        spans = [(0.0, 4.0), (4.7, 8.7), (9.0, 10.5), (10.6, 14.6)]
        prints = [heard(people[w], rng) for w in (0, 1, 0, 1)]
        prints[2] = voices(1, seed=99)[0]
        who = mr.who_spoke(spans, prints)
        self.assertEqual(len(set(who)), 2)
        self.assertEqual(who[:2] + who[3:], [0, 1, 1])

    def test_nothing_but_short_things_are_still_told_apart(self):
        for length in (0.6, 1.5):
            spans, prints = meeting([0, 1, 0, 1], length=length)
            self.assertEqual(mr.who_spoke(spans, prints), [0, 1, 0, 1], length)

    def test_no_voiceprints_at_all(self):
        self.assertEqual(mr.who_spoke([(0, 0.2), (1, 1.2)], [None, None]), [0, 0])
        self.assertEqual(mr.who_spoke([], []), [])

    def test_a_missing_voiceprint_is_a_short_thing_said(self):
        spans, prints = meeting([0, 1, 1])
        prints[2] = None
        self.assertEqual(mr.who_spoke(spans, prints), [0, 1, 1])


class Clusters(unittest.TestCase):
    def test_average_linkage_does_not_chain(self):
        # A line of points, each near the next: joined pair by pair at the
        # nearest, the ends would be one group though they are far apart.
        angle = numpy.linspace(0, numpy.pi / 2, 12)
        line = numpy.stack([numpy.cos(angle), numpy.sin(angle)], axis=1)
        groups = mr.clusters(line, apart=0.25)
        self.assertNotEqual(groups[0], groups[-1])

    def test_the_same_voice_is_one_group(self):
        groups = mr.clusters([[1, 0], [0.99, 0.1], [1, -0.05]])
        self.assertEqual(len(set(groups)), 1)

    def test_scale_does_not_matter(self):
        self.assertEqual(len(set(mr.clusters([[1, 0], [50, 1], [0, 3], [0.1, 9]]))), 2)

    def test_none(self):
        self.assertEqual(mr.clusters([]), [])


class WhatItIsTold(unittest.TestCase):
    def test_stop_and_cancel(self):
        self.assertEqual(list(mr.commands(['{"stop": true}\n', '{"cancel": true}\n'])),
                         ["stop", "cancel"])

    def test_anything_else_is_passed_over(self):
        lines = ["not json\n", "[1]\n", '{"stop": false}\n', '{"stop": "yes"}\n',
                 '{"other": 1}\n', "\n"]
        self.assertEqual(list(mr.commands(lines, file=True)), [])

    def test_nothing_after_a_cancel(self):
        self.assertEqual(list(mr.commands(['{"cancel": true}\n', '{"stop": true}\n'])),
                         ["cancel"])

    def test_the_kiosk_going_away_is_a_cancel(self):
        self.assertEqual(list(mr.commands([])), ["cancel"])
        self.assertEqual(list(mr.commands(['{"stop": true}\n'])), ["stop", "cancel"])

    def test_but_not_when_hearing_a_file(self):
        self.assertEqual(list(mr.commands([], file=True)), [])

    def test_heeded(self):
        stopping, cancelled = mr.Stopping(), []
        said = told(lambda: mr.heed(['{"stop": true}\n', '{"stop": true}\n'], stopping.now,
                                    lambda: cancelled.append(1), False))
        self.assertTrue(stopping.asked)
        # Said once, however often it is told.
        self.assertEqual(said, [{"event": "stopping"}])
        self.assertEqual(cancelled, [1])


class Words(unittest.TestCase):
    def test_tidied(self):
        self.assertEqual(mr.words("  Right,  shall we\nstart? "), "Right, shall we start?")

    def test_no_words_is_nothing(self):
        for text in ["", " ", ".", " - ", "...", "?!"]:
            self.assertEqual(mr.words(text), "", repr(text))

    def test_a_number_is_a_word(self):
        self.assertEqual(mr.words("42."), "42.")


class Pieces(unittest.TestCase):
    def test_most_things_said_are_left_whole(self):
        samples = numpy.zeros(mr.RATE * 12)
        (start, piece), = mr.pieces(3.5, samples)
        self.assertEqual((start, len(piece)), (3.5, len(samples)))
        self.assertEqual(len(mr.pieces(0, numpy.zeros(int(mr.RATE * mr.LONGEST)))), 1)

    def test_a_long_one_is_cut_evenly(self):
        cut = mr.pieces(10.0, numpy.zeros(mr.RATE * 45))
        self.assertEqual([round(s, 2) for s, _ in cut], [10.0, 25.0, 40.0])
        self.assertEqual([len(p) for _, p in cut], [mr.RATE * 15] * 3)


class Level(unittest.TestCase):
    def test_the_scale(self):
        self.assertEqual(mr.meter(0), 0.0)
        self.assertEqual(mr.meter(32768), 1.0)
        self.assertEqual(mr.meter(40000), 1.0)
        self.assertEqual(mr.meter(32768 * 10 ** (-30 / 20)), 0.5)
        self.assertEqual(mr.meter(32768 * 10 ** (-60 / 20)), 0.0)
        self.assertEqual(mr.meter(1), 0.0)  # -90 dBFS

    def test_louder_is_further_up(self):
        levels = [mr.meter(r) for r in (50, 300, 3000, 20000)]
        self.assertEqual(levels, sorted(levels))

    def test_five_times_a_second(self):
        gauge = mr.Meter()
        tone = (numpy.sin(numpy.arange(mr.CHUNK) / 5) * 3000).astype(numpy.int16)
        levels = [gauge.chunk(tone) for _ in range(10)]
        self.assertEqual([lv is not None for lv in levels], [False, True] * 5)
        # A sine of peak 3000 is about -23.8 dBFS.
        self.assertAlmostEqual(levels[1], 0.60, places=2)

    def test_large_samples_do_not_overflow(self):
        self.assertEqual(mr.Meter().chunk(numpy.full(mr.RATE, -32768, dtype=numpy.int16)), 1.0)


class TheMeeting(unittest.TestCase):
    """The meeting, with stand-ins: the sound is a number, the recogniser
    looks up its words, and its voiceprint points one of four ways by it."""

    def make(self):
        texts = {}

        def hear(samples):
            return texts.get(round(float(samples[0]), 3), "")

        def voice(samples):
            v = numpy.zeros(4)
            v[int(samples[0]) % 4] = 1
            return v

        return mr.Meeting(hear, voice), texts

    def test_events(self):
        meeting, texts = self.make()
        texts.update({0: "Shall we start?", 1: " . ", 2: "Yes,  let's."})

        def run():
            meeting.said(1.0, numpy.zeros(mr.RATE * 3, dtype=numpy.float32))
            meeting.said(5.0, numpy.ones(mr.RATE * 2, dtype=numpy.float32))  # a cough
            meeting.said(8.25, numpy.full(mr.RATE * 3, 2, dtype=numpy.float32))
            meeting.finish(63.04)

        self.assertEqual(told(run), [
            {"event": "segment", "id": 0, "start": 1.0, "end": 4.0, "text": "Shall we start?"},
            # The cough is not said, and takes no id.
            {"event": "segment", "id": 1, "start": 8.25, "end": 11.25, "text": "Yes, let's."},
            {"event": "speakers", "count": 2, "of": {"0": 0, "1": 1}},
            {"event": "done", "seconds": 63.0},
        ])

    def test_a_long_thing_said_is_several_segments(self):
        meeting, texts = self.make()
        texts[0] = "On and on."
        said = told(lambda: meeting.said(0.0, numpy.zeros(mr.RATE * 30, dtype=numpy.float32)))
        self.assertEqual([(s["id"], s["start"], s["end"]) for s in said],
                         [(0, 0.0, 15.0), (1, 15.0, 30.0)])

    def test_nothing_said(self):
        meeting, _ = self.make()
        self.assertEqual(told(lambda: meeting.finish(4.0, count=2)), [
            {"event": "speakers", "count": 0, "of": {}},
            {"event": "done", "seconds": 4.0},
        ])

    def test_the_voiceprints_are_let_go(self):
        meeting, texts = self.make()
        texts[0] = "Hello."
        told(lambda: (meeting.said(0, numpy.zeros(mr.RATE * 2, dtype=numpy.float32)),
                      meeting.finish(2)))
        self.assertEqual(meeting.voiceprints, [])


class Finder:
    """A stand-in for Silero: any sound that isn't silence is speech, and
    a tenth of a second's silence after it ends it."""

    class Segment:
        def __init__(self, start, samples):
            self.start, self.samples = start, list(samples)

    def __init__(self):
        self.at = 0
        self.speech = None
        self.ready = []

    def accept_waveform(self, samples):
        if numpy.any(samples):
            if self.speech is None:
                self.speech = (self.at, [])
            self.speech[1].extend(samples)
        elif self.speech is not None:
            self.ready.append(self.Segment(*self.speech))
            self.speech = None
        self.at += len(samples)

    def flush(self):
        if self.speech is not None:
            self.ready.append(self.Segment(*self.speech))
            self.speech = None

    def empty(self):
        return not self.ready

    @property
    def front(self):
        return self.ready[0]

    def pop(self):
        self.ready.pop(0)


class Listening(unittest.TestCase):
    """The thread that hears: the meter, things said, and stopping."""

    @staticmethod
    def sound(*tenths):
        """Raw sound, a tenth of a second per number: 0 silence, else loud."""
        return b"".join(numpy.full(mr.CHUNK, 8000 if t else 0, dtype=numpy.int16).tobytes()
                        for t in tenths)

    def listen(self, raw, file=True, stopping=None, sound=None):
        found = queue.Queue()
        stopping = stopping or mr.Stopping()
        said = told(lambda: mr.listen(io.BytesIO(raw), sound, Finder(), found, stopping, file))
        items = []
        while not found.empty():
            items.append(found.get())
        return said, items

    def test_a_recording_to_its_end(self):
        said, items = self.listen(self.sound(0, 0, 1, 1, 1, 0, 0, 1, 1, 0))
        self.assertEqual([s["event"] for s in said], ["level"] * 5 + ["stopping"])
        self.assertEqual(said[-1], {"event": "stopping"})
        self.assertEqual([(w, round(t, 2), len(s) / mr.RATE) for w, t, s in items[:2]],
                         [("said", 0.2, 0.3), ("said", 0.7, 0.2)])
        self.assertEqual(items[-1], ("ended", 1.0))

    def test_the_microphone_stopping_says_why(self):
        said, _ = self.listen(self.sound(0, 0), file=False)
        self.assertEqual(said[-1], {"event": "stopping", "why": "the microphone stopped"})

    def test_whatever_is_being_said_at_the_end_is_kept(self):
        _, items = self.listen(self.sound(0, 1, 1, 1))
        self.assertEqual([(w, round(t, 2)) for w, t, *_ in items], [("said", 0.1), ("ended", 0.4)])

    def test_the_first_tenth_already_heard(self):
        _, items = self.listen(self.sound(0), sound=self.sound(1))
        self.assertEqual([(w, round(t, 2)) for w, t, *_ in items], [("said", 0.0), ("ended", 0.2)])

    def test_told_to_stop_it_hears_no_more(self):
        stopping = mr.Stopping()
        told(stopping.now)
        _, items = self.listen(self.sound(1, 1, 1), stopping=stopping)
        self.assertEqual(items, [("ended", 0.0)])

    def test_the_microphone_is_let_go_before_the_last_words_are_made(self):
        class Recorder:
            killed = 0

            def kill(self):
                self.killed += 1

        recorder, found, stopping = Recorder(), queue.Queue(), mr.Stopping()
        told(stopping.now)
        told(lambda: mr.listen(io.BytesIO(self.sound(1)), None, Finder(), found, stopping,
                               False, recorder))
        self.assertEqual(recorder.killed, 1)

    def test_a_failure_is_handed_over(self):
        class Broken:
            def read(self, size):
                raise OSError("gone")

        found = queue.Queue()
        told(lambda: mr.listen(Broken(), None, Finder(), found, mr.Stopping(), False))
        self.assertEqual(found.get(), ("failed", "gone"))


class Recordings(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()

    def tearDown(self):
        self.folder.cleanup()

    def wav(self, samples, channels=1, rate=mr.RATE, width=2):
        path = os.path.join(self.folder.name, "meeting.wav")
        with wave.open(path, "wb") as f:
            f.setnchannels(channels)
            f.setsampwidth(width)
            f.setframerate(rate)
            f.writeframes(numpy.asarray(samples, dtype=numpy.int16 if width == 2 else numpy.uint8).tobytes())
        return path

    def open(self, path):
        recording = mr.Recording(path)
        self.addCleanup(recording.close)
        return recording

    def test_a_wav(self):
        recording = self.open(self.wav([1, 2, 3, 4]))
        self.assertEqual(recording.read(4), numpy.array([1, 2], dtype=numpy.int16).tobytes())
        self.assertEqual(recording.read(100), numpy.array([3, 4], dtype=numpy.int16).tobytes())
        self.assertEqual(recording.read(100), b"")

    def test_stereo_is_mixed_down(self):
        recording = self.open(self.wav([100, 300, -50, -150], channels=2))
        self.assertEqual(recording.read(100), numpy.array([200, -100], dtype=numpy.int16).tobytes())

    def test_another_rate_is_refused_saying_how_to_convert_it(self):
        with self.assertRaises(mr.CantStart) as caught:
            mr.Recording(self.wav([0] * 10, rate=44100))
        self.assertIn("16 kHz", str(caught.exception))
        self.assertIn("ffmpeg", str(caught.exception))
        with self.assertRaises(mr.CantStart):
            mr.Recording(self.wav([0] * 10, width=1))

    def test_raw_sound_as_it_is(self):
        path = os.path.join(self.folder.name, "meeting.raw")
        with open(path, "wb") as f:
            f.write(b"\x01\x00\x02\x00")
        self.assertEqual(self.open(path).read(100), b"\x01\x00\x02\x00")

    def test_through_a_pipe(self):
        with open(self.wav([1, 2]), "rb") as f:
            wav = f.read()
        for sound in (b"\x01\x00\x02\x00", wav):
            read, write = os.pipe()
            os.write(write, sound)
            os.close(write)
            recording = self.open(f"/dev/fd/{read}")
            os.close(read)
            self.assertEqual(recording.read(100), b"\x01\x00\x02\x00")

    def test_no_such_file(self):
        with self.assertRaises(mr.CantStart):
            mr.Recording(os.path.join(self.folder.name, "nothing.wav"))


class Missing(unittest.TestCase):
    def test_says_what_to_run(self):
        # Without sherpa-onnx (as on a desktop) or without the models (as
        # in an empty folder), it says how to get them.
        with tempfile.TemporaryDirectory() as empty:
            with self.assertRaises(mr.CantStart) as caught:
                mr.load(empty)
        self.assertIn("scripts/setup-voice.sh", str(caught.exception))


if __name__ == "__main__":
    unittest.main()
