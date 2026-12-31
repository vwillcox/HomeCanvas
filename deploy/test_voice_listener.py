"""Tests for how the listener cuts up what it hears and knows its name.

Run from the repository root:  python3 -m unittest deploy/test_voice_listener.py

No microphone and no recogniser needed: Hearing is fed how loud each moment
was, and `woken` the words a recogniser made.
"""
import contextlib
import io
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import tiny_asr  # noqa: E402
import voice_listener as vl  # noqa: E402

LOUD, QUIET = 2000.0, 15.0


def hear(levels):
    """What Hearing hands back for `levels`, a tenth of a second each: the
    length of each thing said, in tenths."""
    hearing = vl.Hearing()
    said = []
    for level in levels:
        sound = hearing.chunk(b"..", level)
        if sound is not None:
            said.append(len(sound) // 2)
    return said


class ThingsSaid(unittest.TestCase):
    def test_nothing_is_said_in_a_quiet_room(self):
        self.assertEqual(hear([QUIET] * 200), [])

    def test_a_sentence_is_handed_over_once_it_is_quiet_after_it(self):
        room = [QUIET] * 20
        self.assertEqual(hear(room + [LOUD] * 12 + [QUIET] * 5), [])
        # The lead-in before it, the sentence, and the quiet that ended it.
        self.assertEqual(hear(room + [LOUD] * 12 + [QUIET] * 6), [3 + 12 + 6])

    def test_a_short_pause_is_part_of_the_sentence(self):
        levels = [QUIET] * 20 + [LOUD] * 6 + [QUIET] * 4 + [LOUD] * 8 + [QUIET] * 6
        self.assertEqual(hear(levels), [3 + 6 + 4 + 8 + 6])

    def test_a_long_pause_makes_two_of_it(self):
        # "Hey canvas" … and then, after a think, the rest.
        levels = [QUIET] * 20 + [LOUD] * 6 + [QUIET] * 15 + [LOUD] * 8 + [QUIET] * 6
        self.assertEqual(len(hear(levels)), 2)

    def test_a_knock_is_not_a_word(self):
        self.assertEqual(hear([QUIET] * 20 + [LOUD] * 2 + [QUIET] * 10), [])

    def test_sound_that_goes_on_and_on_is_let_go_by(self):
        # The television: never a breath, so never a thing said.
        self.assertEqual(hear([QUIET] * 20 + [LOUD, QUIET] * 100), [])

    def test_and_it_listens_again_once_that_stops(self):
        droning = [QUIET] * 20 + [LOUD, QUIET] * 100
        after = [QUIET] * 60 + [LOUD] * 10 + [QUIET] * 6
        self.assertEqual(len(hear(droning + after)), 1)

    def test_speech_is_judged_against_the_room(self):
        # Over music, the music is not somebody talking; louder than it is.
        music = [600.0] * 60
        self.assertEqual(hear(music + [900.0] * 10 + music), [])
        self.assertEqual(len(hear(music + [3000.0] * 10 + [600.0] * 6)), 1)


class TheWakeWords(unittest.TestCase):
    def test_as_they_are(self):
        self.assertEqual(vl.woken("Hey, canvas."), 2)
        self.assertEqual(vl.woken("hey canvas show stocks"), 2)
        self.assertEqual(vl.woken("Canvas, next page."), 1)

    def test_as_they_have_been_heard_at_the_panel(self):
        for text in [
            "Hey, Cambus.",
            "Hey, Congress.",
            "Hey, Douglas,",
            "A canvas",
            "Hedy canvas.",
            "Hate canvas",
            "hey, countless, show me the news.",
        ]:
            self.assertTrue(vl.woken(text), text)

    def test_not_other_things_said_in_the_room(self):
        for text in [
            "",
            "And he said,",
            "Hey, tell us.",
            "Take on this.",
            "Hey, can you pass me that",
            "Show stocks",
            "Next page",
            "Congress voted today",
            "I spoke to Douglas about it",
            # Far enough in, it is being talked about, not talked to.
            "I think we should paint it on a canvas",
        ]:
            self.assertFalse(vl.woken(text), text)

    def test_where_they_end_says_whether_anything_followed(self):
        self.assertEqual(len(vl.words("Hey, canvas.")) - vl.woken("Hey, canvas."), 0)
        self.assertEqual(
            len(vl.words("Hey canvas, next page")) - vl.woken("Hey canvas, next page"), 2
        )


class Answers(unittest.TestCase):
    """The kiosk asks something out loud, then has whatever is said next
    taken, without the wake words."""

    def test_how_long_to_listen(self):
        self.assertEqual(vl.listen_for({"listen": 7}), 70)
        self.assertEqual(vl.listen_for({"listen": 2.5}), 25)
        # Never for long: the room is not to be listened to all day.
        self.assertEqual(vl.listen_for({"listen": 3600}), 300)
        for nothing in ({}, {"listen": "soon"}, {"listen": None}, {"listen": -4}):
            self.assertEqual(vl.listen_for(nothing), 0)

    def test_what_it_is_told_a_line_at_a_time(self):
        inbox = []
        vl.told(['{"listen": 7}\n', "not json\n", "[1]\n", '{"other": 1}\n'], inbox)
        self.assertEqual(inbox, [{"listen": 7}, {"other": 1}])

    def test_the_panel_asking_is_dropped(self):
        hearing = vl.Hearing()
        for _ in range(10):
            hearing.chunk(b"..", QUIET)
        for _ in range(8):
            hearing.chunk(b"..", LOUD)  # "Heater on or off?", half heard
        hearing.drop()
        said = [hearing.chunk(b"..", QUIET) for _ in range(10)]
        self.assertEqual([s for s in said if s is not None], [])
        # And the room is still known: a quiet room's hiss is not talk.
        self.assertGreater(len(hearing.levels), 10)

    def test_a_one_word_answer_is_not_a_knock(self):
        def said(shortest):
            hearing = vl.Hearing()
            hearing.shortest = shortest
            out = []
            for level in [QUIET] * 10 + [LOUD] * 2 + [QUIET] * 8:
                sound = hearing.chunk(b"..", level)
                if sound is not None:
                    out.append(sound)
            return out

        self.assertEqual(said(vl.Hearing.SHORTEST), [])
        self.assertEqual(len(said(2)), 1)


class Recognisers(unittest.TestCase):
    """Which are loaded, and in what order, with stand-ins for them."""

    def test_tinyasr_first_told_the_wake_words_then_moonshine(self):
        got = vl.load_recognisers(
            "hey jarvis",
            tiny_asr=lambda models, expect: ("tinyasr", models, expect),
            moonshine=lambda model: ("moonshine", model),
        )
        self.assertEqual(
            got, [("tinyasr", vl.MODELS, "hey jarvis"), ("moonshine", vl.MOONSHINE)]
        )

    def test_without_tinyasr_the_two_moonshines(self):
        def missing(models, expect):
            raise OSError("no such file")

        with contextlib.redirect_stderr(io.StringIO()) as said:
            got = vl.load_recognisers(tiny_asr=missing, moonshine=lambda model: model)
        self.assertEqual(got, [vl.MOONSHINE, vl.MOONSHINE_SMALL])
        self.assertIn("no such file", said.getvalue())

    def test_without_moonshine_it_says_so(self):
        def missing(model):
            raise OSError("no model")

        with self.assertRaises(OSError):
            vl.load_recognisers(tiny_asr=lambda models, expect: "t", moonshine=missing)

    def test_there_is_a_library_for_a_pi_and_for_a_pc(self):
        for machine in ("aarch64", "x86_64"):
            path = os.path.join(tiny_asr.FOLDER, machine, "libtinyasr.so")
            with open(path, "rb") as f:
                self.assertEqual(f.read(4), b"\x7fELF", path)

    @unittest.skipUnless(os.path.exists(tiny_asr.library()), "no tinyasr for this machine")
    def test_a_missing_model_is_said_and_not_a_crash(self):
        with self.assertRaises(RuntimeError):
            tiny_asr.TinyAsr("/nowhere")


class Loudness(unittest.TestCase):
    def test_of_silence_and_of_a_steady_level(self):
        self.assertEqual(vl.loudness(struct.pack("<4h", 0, 0, 0, 0)), 0)
        self.assertEqual(vl.loudness(struct.pack("<4h", 100, -100, 100, -100)), 100)
        self.assertEqual(vl.loudness(b""), 0)


if __name__ == "__main__":
    unittest.main()
