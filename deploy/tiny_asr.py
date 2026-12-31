"""tinyasr, a small speech recogniser, for the voice listener.

The library is deploy/tinyasr/<machine>/libtinyasr.so, built from
https://github.com/dkaraush/tinyasr (see deploy/tinyasr/README.md); its model
is downloaded by scripts/setup-voice.sh. Everything runs on this machine.

It can be told a phrase to expect. Told the wake words, it hears them far
more often than a recogniser that has never met them.
"""

import ctypes
import json
import os
import platform

FOLDER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tinyasr")
MODEL = "tinyasr-en-ru-uk.tzf"
# tinyasr's own copy: the note taker's silero_vad.onnx is another version.
SPEECH_FINDER = "tinyasr-silero-vad.onnx"
# What the header calls version 10; another may take other arguments.
VERSION = 10


def library():
    """Where the library for this machine is, if there is one."""
    return os.path.join(FOLDER, platform.machine(), "libtinyasr.so")


def _bound(path):
    """The library, with the functions used here described."""
    lib = ctypes.CDLL(path)
    pointer, text, size = ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t
    for name, result, arguments in (
        ("version", ctypes.c_uint32, []),
        ("load_file", pointer, [text, text, text, size]),
        ("set_threads", None, [pointer, ctypes.c_uint32]),
        ("file_new", pointer, [pointer, text, ctypes.c_uint32, text, size]),
        ("file_set_context", None, [pointer, text, text, text, ctypes.c_float]),
        ("file_push", None, [pointer, pointer, size]),
        ("file_finish", None, [pointer]),
        ("file_next", text, [pointer]),
        ("file_free", None, [pointer]),
    ):
        function = getattr(lib, f"tinyasr_{name}")
        function.restype, function.argtypes = result, arguments
    if lib.tinyasr_version() != VERSION:
        raise RuntimeError(f"tinyasr is version {lib.tinyasr_version()}, not {VERSION}")
    return lib


class TinyAsr:
    """The recogniser, loaded. Raises when the library or its model is not
    there, or not whole."""

    def __init__(self, models, expect="", threads=2):
        self._lib = _bound(library())
        self._why = ctypes.create_string_buffer(512)
        self._expect = expect.encode()
        self._models = self._lib.tinyasr_load_file(
            os.path.join(models, MODEL).encode(),
            os.path.join(models, SPEECH_FINDER).encode(),
            self._why, len(self._why),
        )
        if not self._models:
            raise RuntimeError(self._why.value.decode(errors="replace"))
        self._lib.tinyasr_set_threads(self._models, threads)

    def hear(self, samples):
        """The words in [samples]: 16 kHz mono, a numpy array of float32."""
        lib = self._lib
        heard = lib.tinyasr_file_new(self._models, b"en", 0, self._why, len(self._why))
        if not heard:
            raise RuntimeError(self._why.value.decode(errors="replace"))
        try:
            if self._expect:
                lib.tinyasr_file_set_context(heard, self._expect, None, None, 0.0)
            lib.tinyasr_file_push(heard, samples.ctypes.data, len(samples))
            lib.tinyasr_file_finish(heard)
            words = []
            while (piece := lib.tinyasr_file_next(heard)) is not None:
                words += [word["text"] for word in json.loads(piece)]
            return " ".join(words)
        finally:
            lib.tinyasr_file_free(heard)
