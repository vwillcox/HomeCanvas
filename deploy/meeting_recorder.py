#!/usr/bin/env python3
"""Takes the notes of a meeting: hears it, writes down what is said as it is
said, and works out at the end who said which.

Everything happens on this machine. The microphone is read through PipeWire,
and the speech is found, turned into words and told apart by voice here, by
sherpa-onnx. The sound itself is never written anywhere: each thing said is
held in memory just long enough to be made into words and into a
voiceprint (a short list of numbers that says what the voice was like, and
nothing of what it said), and is then let go. The voiceprints are let go
too, once the speakers have been worked out.

Each thing it has to tell is a line of JSON on standard output:

    {"event": "ready"}                      the models are loaded and the
                                            microphone is open
    {"event": "level", "value": 0.42}       how loud the room is, 0 to 1,
                                            about five times a second: for
                                            a meter, to show it is hearing
    {"event": "segment", "id": 0, "start": 12.34, "end": 17.8, "text": "…"}
                                            something said, as words, once
                                            its speaker pauses; times in
                                            seconds from the start, ids
                                            counting up from 0
    {"event": "stopping"}                   told to stop, and finishing off.
                                            With "why" when it wasn't told:
                                            "the microphone stopped"
    {"event": "speakers", "count": 2, "of": {"0": 0, "1": 1, "2": 0}}
                                            who said each thing: segment id
                                            to speaker, the speakers
                                            numbered from 0 in the order
                                            they first spoke
    {"event": "done", "seconds": 1834.2}    how long the meeting was; and
                                            with that it has finished
    {"event": "error", "message": "…"}      and why it can't go on

And it is told, a line of JSON on standard input:

    {"stop": true}                          the meeting is over: finish the
                                            last thing said, work out who
                                            said what, and say so
    {"cancel": true}                        throw it all away and say
                                            nothing more

The end of standard input is taken as a cancel: the kiosk has gone, and
nothing is kept for nobody.

Run by the kiosk while a meeting is being noted, with the Python that has
sherpa-onnx in it, at a lower priority than the panel itself:

    nice -n 10 ~/.local/share/homecanvas/voice/venv/bin/python deploy/meeting_recorder.py

`--target NODE` hears a particular PipeWire microphone rather than the
default one. `--speakers N` says how many people there were, when that is
known, rather than leaving it to be worked out. `--from FILE` hears a
recording instead of the room (a 16 kHz 16-bit WAV, or raw sound like the
listener's `--from`), as fast as it can, and stops at its end; standard
input can still stop or cancel it, but its end cancels nothing, so it can
be tried from a terminal. `--models FOLDER` is where the models are, when
not in the usual place.
"""

import argparse
import bisect
import collections
import json
import math
import os
import queue
import select
import subprocess
import sys
import threading
import wave

import numpy

RATE = 16000
# A tenth of a second of sound at a time, in samples.
CHUNK = RATE // 10

MODELS = os.path.expanduser("~/.local/share/homecanvas/voice/models")
# What hears where speech starts and stops: Silero's voice activity
# detector, which tells talking from a kettle far better than loudness can.
FINDER = "silero_vad.onnx"
# What makes words of it: the larger of the voice listener's two
# recognisers. The listener runs both because it needs every "hey canvas";
# notes need the better one, and only it.
WORDS = "sherpa-onnx-moonshine-base-en-int8"
WORDS_FILES = ["preprocess.onnx", "encode.int8.onnx", "uncached_decode.int8.onnx",
               "cached_decode.int8.onnx", "tokens.txt"]
# What tells voices apart: 3D-Speaker's CAM++, trained on thousands of
# English speakers (VoxCeleb). Of the voiceprint models sherpa-onnx offers,
# it told the test meetings' voices apart best for its size and speed on the
# Pi: about a thirtieth of the time the talking took.
VOICES = "3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx"

# A pause this long, in seconds, ends a thing said. Shorter, and a breath in
# the middle of a sentence cuts it in two; longer, and one person's answer
# runs into the other's question, and can't then be told apart.
PAUSE = 0.5
# Moonshine makes the best of up to about twenty seconds at a time; given
# more it starts to lose its place. Anything longer is cut into pieces.
LONGEST = 20.0
# Talking for this long without a pause, the finder takes the next breath,
# however short, as the end (sherpa-onnx's own way of keeping things short),
# so the cut is rarely in the middle of a word.
BREATH = 15.0
# Less than a second of a voice is too little to tell whose it is: "yes",
# "mm", a laugh. Those are given to whoever spoke nearest them in time.
SHORTEST = 1.0
# Two and a half seconds or more is enough to tell a new voice by. Less is
# enough to say which of the voices already heard it is most like, but not
# that it is nobody's: in real recordings, second-and-a-half pieces of one
# man's voice were often as far apart as two different men.
SURE = 2.5
# How unalike voiceprints must be on average, as cosine distance (0 the
# same, 1 nothing in common), to be taken for two people. In recordings of
# real people, one voice's things said were on average 0.35 apart and two
# people's 0.79. In test meetings of synthetic voices, much below this one
# man's voice was split in two, and much above it two women's were taken
# for one; one person taken for two muddles the notes more.
APART = 0.6

# Two threads talk at once (the meter, and what is written down), and a
# cancel hushes both: a line is written whole, or not at all.
SAYING = threading.Lock()
HUSHED = threading.Event()


def say(event, **more):
    with SAYING:
        if not HUSHED.is_set():
            print(json.dumps({"event": event, **more}), flush=True)


class CantStart(Exception):
    """Why the note taker can't start, put so whoever reads it knows what
    to do about it."""


def meter(rms):
    """How far up the meter sound comes, from [rms], the root mean square
    of its 16-bit samples: 0 at -60 dBFS or quieter, 1 at as loud as can
    be, and evenly in decibels between, which is roughly how loud things
    sound, rather than how big their numbers are."""
    if rms <= 0:
        return 0.0
    decibels = 20 * math.log10(rms / 32768)
    return round(min(1.0, max(0.0, (decibels + 60) / 60)), 2)


class Meter:
    """Turns the sound into a level for the meter, five times a second.

    Pure, and fed 16-bit samples, so it can be tested with numbers.
    """

    EVERY = RATE // 5

    def __init__(self):
        self.squares = 0.0
        self.count = 0

    def chunk(self, samples):
        """Another piece of sound. A level, once a fifth of a second has
        been heard since the last; otherwise None."""
        samples = numpy.asarray(samples, dtype=numpy.float64)
        self.squares += float(numpy.dot(samples, samples))
        self.count += len(samples)
        if self.count < self.EVERY:
            return None
        level = meter(math.sqrt(self.squares / self.count))
        self.squares, self.count = 0.0, 0
        return level


def words(text):
    """[text] as the recogniser made it, tidied: its spaces evened out, and
    nothing at all when there are no words in it. Moonshine sometimes makes
    a lone "." of a cough, or a scraped chair."""
    text = " ".join(text.split())
    return text if any(c.isalnum() for c in text) else ""


def pieces(start, samples, longest=LONGEST):
    """A thing said, [start] seconds in, cut into equal pieces of no more
    than [longest] seconds: (start, samples) for each. Almost always the
    one piece, as it was."""
    most = int(longest * RATE)
    count = max(1, -(-len(samples) // most))
    size = -(-len(samples) // count)
    return [(start + i * size / RATE, samples[i * size:(i + 1) * size])
            for i in range(count)]


def commands(stream, file=False):
    """What the kiosk tells this, from [stream], a line of JSON at a time:
    "stop" or "cancel", as they come. Anything else is passed over. A
    cancel is the last; and so is the end of the stream, which is a cancel
    too, unless a [file] is being heard rather than the room."""
    for line in stream:
        try:
            message = json.loads(line)
        except ValueError:
            continue
        if not isinstance(message, dict):
            continue
        if message.get("cancel") is True:
            yield "cancel"
            return
        if message.get("stop") is True:
            yield "stop"
    if not file:
        yield "cancel"


def unit(vectors):
    """[vectors] made all the same length, so only their direction counts."""
    x = numpy.asarray(vectors, dtype=numpy.float64)
    return x / numpy.maximum(numpy.linalg.norm(x, axis=1, keepdims=True), 1e-12)


def clusters(voiceprints, apart=APART, count=None):
    """Groups [voiceprints] by voice: a group number for each, the same
    number for the same voice.

    Every voiceprint starts as a group of its own, and the two most alike
    groups are joined, again and again, until the most alike left are
    [apart] or more, or, when [count] is given, until there are that many.
    How alike two groups are is the average cosine distance between their
    members ("average linkage"): not the nearest pair, so one muddled
    voiceprint can't chain two people together, nor the furthest, so one
    odd moment can't keep a person in two.
    """
    n = len(voiceprints)
    if not n:
        return []
    x = unit(voiceprints)
    far = 1 - x @ x.T
    numpy.fill_diagonal(far, numpy.inf)
    sizes = numpy.ones(n)
    group = numpy.arange(n)
    # Each group's nearest other group, and how near: kept up to date as
    # groups are joined, so as not to search every pair every time.
    near = far.argmin(axis=1)
    best = far[numpy.arange(n), near]
    left = n
    while left > max(1, count or 1):
        i = int(best.argmin())
        j = int(near[i])
        if count is None and best[i] >= apart:
            break
        # j joins i. Average linkage: i's distance to anything else is now
        # the average of i's and j's, weighted by how many each had.
        joined = (sizes[i] * far[i] + sizes[j] * far[j]) / (sizes[i] + sizes[j])
        far[i], far[:, i] = joined, joined
        far[j], far[:, j] = numpy.inf, numpy.inf
        far[i, i] = numpy.inf
        sizes[i] += sizes[j]
        group[group == j] = i
        best[j] = numpy.inf
        left -= 1
        # Only groups whose nearest was i or j can have a new nearest: the
        # joined group is never nearer to anything than both halves were.
        for k in numpy.flatnonzero(((near == i) | (near == j)) & (best < numpy.inf)):
            near[k] = far[k].argmin()
            best[k] = far[k, near[k]]
        near[i] = far[i].argmin()
        best[i] = far[i, near[i]]
    return [int(g) for g in group]


def who_spoke(spans, voiceprints, count=None, apart=APART):
    """Who said each thing: a speaker number for each of [spans], each
    (start, end) in seconds and in order, from its voiceprint (None when
    there wasn't enough of it to make one).

    How long each thing went on decides how far its voiceprint is trusted.
    Things said for SURE seconds or more are grouped into voices. Things
    said for SHORTEST seconds or more join whichever of those voices they
    are most like, but can't start a new one. Anything shorter is given to
    whoever spoke nearest it in time. When nothing went on long enough,
    whatever there is is grouped, rather than nothing. The speakers are
    numbered from 0 in the order they first spoke.
    """
    n = len(spans)
    length = [end - start if v is not None else -1.0
              for (start, end), v in zip(spans, voiceprints)]
    for least in (SURE, SHORTEST, 0.0):
        sure = [i for i in range(n) if length[i] >= least]
        if sure:
            break
    else:
        return [0] * n
    group = dict(zip(sure, clusters([voiceprints[i] for i in sure], apart, count)))

    fair = [i for i in range(n) if i not in group and length[i] >= SHORTEST]
    if fair:
        # Most like: the least average distance to the voice's members,
        # as the grouping itself measures it.
        names = sorted(set(group.values()))
        members = unit([voiceprints[i] for i in sure])
        middles = numpy.stack([members[[group[i] == g for i in sure]].mean(axis=0)
                               for g in names])
        # (Letting several such things that are like each other but like
        # none of the voices make a new one was tried: it made more people
        # who weren't there than it found who were.)
        for i, likeness in zip(fair, unit([voiceprints[i] for i in fair]) @ middles.T):
            group[i] = names[int(likeness.argmax())]

    known = sorted(group)
    for i, (start, end) in enumerate(spans):
        if i in group:
            continue
        # The nearest known one before it and after it; the closer wins,
        # and the one before when they are as close.
        at = bisect.bisect(known, i)
        around = known[max(0, at - 1):at + 1]
        nearest = min(around, key=lambda j: (max(spans[j][0] - end, start - spans[j][1], 0), j))
        group[i] = group[nearest]
    numbers = {}
    return [numbers.setdefault(group[i], len(numbers)) for i in range(n)]


class Meeting:
    """What has been said so far, and in what voice.

    Handed each thing said as the finder cuts it out; makes words of it
    straight away and says them, and keeps when it was said and its
    voiceprint (never the sound) for working out at the end who said what.

    Pure, given its two models as functions ([hear] makes words of sound,
    [voice] a voiceprint, or None), so it can be tested with stand-ins.
    """

    def __init__(self, hear, voice):
        self.hear = hear
        self.voice = voice
        self.spans = []
        self.voiceprints = []

    def said(self, start, samples):
        """A thing said, [start] seconds in, as float samples."""
        for start, piece in pieces(start, samples):
            text = words(self.hear(piece))
            if not text:
                continue  # A cough, a door: no words, so no segment.
            end = start + len(piece) / RATE
            say("segment", id=len(self.spans), start=round(start, 2),
                end=round(end, 2), text=text)
            self.spans.append((start, end))
            self.voiceprints.append(self.voice(piece))

    def finish(self, seconds, count=None):
        """Works out who said what, says so, and says it has finished."""
        who = who_spoke(self.spans, self.voiceprints, count)
        self.voiceprints = []
        say("speakers", count=len(set(who)), of={str(i): w for i, w in enumerate(who)})
        say("done", seconds=round(seconds, 1))


class Stopping:
    """Whether the meeting is over; said, once, when it is."""

    def __init__(self):
        self.lock = threading.Lock()
        self.event = threading.Event()

    @property
    def asked(self):
        return self.event.is_set()

    def now(self, **why):
        with self.lock:
            if self.event.is_set():
                return
            self.event.set()
        say("stopping", **why)


def load(folder):
    """The three models, loaded: the finder, which hears where speech
    starts and stops; and as functions, what makes words of it and what
    makes a voiceprint of it. Raises CantStart, saying what to do, when
    sherpa-onnx or a model isn't there."""
    try:
        import sherpa_onnx
    except ImportError:
        raise CantStart("The speech engine isn't installed. "
                        "Run scripts/setup-voice.sh to set it up.") from None
    gone = [name for name, path in [
        (FINDER, os.path.join(folder, FINDER)),
        (VOICES, os.path.join(folder, VOICES)),
        *[(WORDS, os.path.join(folder, WORDS, f)) for f in WORDS_FILES],
    ] if not os.path.isfile(path)]
    if gone:
        raise CantStart("The note taker's models aren't downloaded ("
                        + ", ".join(dict.fromkeys(gone))
                        + "). Run scripts/setup-voice.sh to download them.")

    config = sherpa_onnx.VadModelConfig()
    config.silero_vad.model = os.path.join(folder, FINDER)
    config.silero_vad.min_silence_duration = PAUSE
    config.silero_vad.max_speech_duration = BREATH
    config.sample_rate = RATE
    # Room for a minute and a half of talk not yet cut out; more than
    # LONGEST, and it grows if it must.
    finder = sherpa_onnx.VoiceActivityDetector(config, buffer_size_in_seconds=90)

    model = os.path.join(folder, WORDS)
    recogniser = sherpa_onnx.OfflineRecognizer.from_moonshine(
        preprocessor=os.path.join(model, "preprocess.onnx"),
        encoder=os.path.join(model, "encode.int8.onnx"),
        uncached_decoder=os.path.join(model, "uncached_decode.int8.onnx"),
        cached_decoder=os.path.join(model, "cached_decode.int8.onnx"),
        tokens=os.path.join(model, "tokens.txt"),
        num_threads=2,
    )
    extractor = sherpa_onnx.SpeakerEmbeddingExtractor(
        sherpa_onnx.SpeakerEmbeddingExtractorConfig(
            model=os.path.join(folder, VOICES), num_threads=2))

    def hear(samples):
        stream = recogniser.create_stream()
        stream.accept_waveform(RATE, samples)
        recogniser.decode_stream(stream)
        return stream.result.text

    def voice(samples):
        stream = extractor.create_stream()
        stream.accept_waveform(RATE, samples)
        stream.input_finished()
        if not extractor.is_ready(stream):
            return None
        return numpy.array(extractor.compute(stream), dtype=numpy.float32)

    return finder, hear, voice


class Recording:
    """A recording to hear instead of the room, read like the microphone:
    16 kHz 16-bit mono, [size] bytes at a time.

    A WAV file must be 16 kHz and 16-bit; more than one channel is mixed
    down to one. Anything else is taken to be raw sound already so, as the
    voice listener's --from takes.
    """

    def __init__(self, path):
        try:
            self.file = open(path, "rb")
        except OSError as exc:
            raise CantStart(f"Can't open {path}: {exc.strerror}") from None
        self.wav = None
        # Looked at, not read, so it works on a pipe, which can't go back.
        if self.file.peek(4)[:4] != b"RIFF":
            return
        try:
            self.wav = wave.open(self.file)
        except (wave.Error, EOFError) as exc:
            self.file.close()
            raise CantStart(f"{path} isn't a WAV file this can read ({exc})") from None
        if self.wav.getsampwidth() != 2 or self.wav.getframerate() != RATE:
            self.file.close()
            raise CantStart(
                f"{path} needs to be 16 kHz 16-bit sound. Convert it first, "
                f"for example: ffmpeg -i {path} -ar 16000 -ac 1 -c:a pcm_s16le out.wav")
        self.channels = self.wav.getnchannels()

    def close(self):
        self.file.close()

    def read(self, size):
        if self.wav is None:
            return self.file.read(size)
        sound = self.wav.readframes(size // 2)
        if self.channels == 1:
            return sound
        samples = numpy.frombuffer(sound, dtype=numpy.int16).reshape(-1, self.channels)
        return samples.mean(axis=1).astype(numpy.int16).tobytes()


def microphone(target=None):
    """pw-record, hearing the microphone as 16 kHz 16-bit mono: the default
    one, whichever that is at the time, or [target], a PipeWire node's
    name. The last few things it complains of are kept, to say why when it
    won't open."""
    command = ["pw-record", "--raw", "--channels=1", f"--rate={RATE}", "--format=s16",
               "--latency=100ms"]
    if target:
        command.append(f"--target={target}")
    try:
        recorder = subprocess.Popen(command + ["-"], stdin=subprocess.DEVNULL,
                                    stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    except FileNotFoundError:
        raise CantStart("pw-record isn't installed, so the microphone can't be heard. "
                        "Run scripts/setup-voice.sh to install it.") from None
    recorder.complaints = collections.deque(maxlen=3)

    def complain():
        for line in recorder.stderr:
            recorder.complaints.append(line.decode(errors="replace").strip())

    recorder.complaining = threading.Thread(target=complain, daemon=True)
    recorder.complaining.start()
    return recorder


def first_sound(recorder, wait=5.0):
    """The microphone's first tenth of a second, which shows it is open.
    Raises CantStart, in pw-record's own words if it had any, when it
    isn't."""
    ready, _, _ = select.select([recorder.stdout], [], [], wait)
    sound = recorder.stdout.read(CHUNK * 2) if ready else b""
    if len(sound) == CHUNK * 2:
        return sound
    recorder.kill()
    recorder.wait()
    recorder.complaining.join(timeout=1)
    why = "; ".join(c for c in recorder.complaints if c)
    if not why:
        why = "pw-record stopped" if ready else f"no sound came for {wait:.0f} seconds"
    raise CantStart(f"The microphone couldn't be opened: {why}.")


def listen(source, sound, finder, found, stopping, file, recorder=None):
    """Hears the meeting until it is stopped or the sound runs out: works
    the meter, and feeds the finder, handing each thing said that it cuts
    out to the main thread through [found], then ("ended", seconds). The
    microphone is let go as soon as it is stopped, not once the last words
    have been made.

    In a thread of its own, so the microphone is read on time, never kept
    waiting while the main thread is busy making words.
    """
    gauge = Meter()
    heard = 0

    def hand_over():
        while not finder.empty():
            segment = finder.front
            found.put(("said", segment.start / RATE,
                       numpy.array(segment.samples, dtype=numpy.float32)))
            finder.pop()

    try:
        while not stopping.asked:
            if sound is None:
                sound = source.read(CHUNK * 2)
            if len(sound) < 2:
                # Unless stopping was what stopped it.
                stopping.now(**({} if file else {"why": "the microphone stopped"}))
                break
            samples = numpy.frombuffer(sound[: len(sound) // 2 * 2], dtype=numpy.int16)
            sound = None
            heard += len(samples)
            level = gauge.chunk(samples)
            if level is not None:
                say("level", value=level)
            finder.accept_waveform(samples.astype(numpy.float32) / 32768)
            hand_over()
        if recorder:
            recorder.kill()
        # Whatever was being said when it stopped is the last thing said.
        finder.flush()
        hand_over()
        found.put(("ended", heard / RATE))
    except Exception as exc:  # noqa: BLE001 - said, for the kiosk to show
        found.put(("failed", str(exc)))


def heed(stream, stop, cancel, file):
    """Does what the kiosk says, as it says it: in a thread of its own."""
    for what in commands(stream, file):
        if what == "stop":
            stop()
        else:
            cancel()


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--target", metavar="NODE", help="the PipeWire microphone to hear")
    parser.add_argument("--speakers", type=int, metavar="N", help="how many people there were")
    parser.add_argument("--from", dest="file", metavar="FILE", help="hear a recording instead")
    parser.add_argument("--models", metavar="FOLDER", default=MODELS, help="where the models are")
    args = parser.parse_args()
    count = args.speakers if args.speakers and args.speakers > 0 else None

    recorder = None
    sound = None
    try:
        finder, hear, voice = load(os.path.expanduser(args.models))
        if args.file:
            source = Recording(args.file)
        else:
            recorder = microphone(args.target)
            source = recorder.stdout
            sound = first_sound(recorder)
    except Exception as exc:  # noqa: BLE001 - said, for the kiosk to show
        say("error", message=str(exc))
        return 1

    def stop():
        stopping.now()
        if recorder:
            # The thread hearing may be waiting on it: this wakes it.
            recorder.kill()

    def cancel():
        # Nothing more is said, nothing is kept, and nothing is waited for:
        # a thing half made into words is simply let go.
        SAYING.acquire(timeout=1)
        HUSHED.set()
        if recorder:
            recorder.kill()
        os._exit(0)

    meeting = Meeting(hear, voice)
    stopping = Stopping()
    found = queue.Queue()
    say("ready")
    threading.Thread(target=heed, args=(sys.stdin, stop, cancel, bool(args.file)),
                     daemon=True).start()
    threading.Thread(target=listen, args=(source, sound, finder, found, stopping,
                                          bool(args.file), recorder), daemon=True).start()

    while True:
        what, *more = found.get()
        if what == "said":
            meeting.said(*more)
        elif what == "failed":
            if recorder:
                recorder.kill()
            say("error", message=more[0])
            return 1
        else:
            meeting.finish(more[0], count)
            return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(0)
