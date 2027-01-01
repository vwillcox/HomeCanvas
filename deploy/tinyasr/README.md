# tinyasr

The speech recogniser voice control hears with, along with Moonshine: see
[VOICE.md](../../VOICE.md). `deploy/tiny_asr.py` uses it.

- **Source:** <https://github.com/dkaraush/tinyasr>, at commit
  `c2e03f26442ab2e4b9e14c3919a85eede2f86d84`, unchanged.
- **Licence:** Apache 2.0, in [LICENSE](LICENSE), the models included.
- **Built with:** Rust 1.100.1, features `c-api`; needs glibc 2.34 or newer
  (Debian 12, Ubuntu 22.04, or later).

It has no releases to download, so the libraries are kept here: `aarch64` for
a Raspberry Pi, `x86_64` for a PC. `build.sh` makes one again, for the
machine it is run on. (The `aarch64` one was built on a PC as a static library,
`--target aarch64-unknown-linux-gnu`, and linked with gcc on a Pi, which has
no Rust.) Its model isn't here: `scripts/setup-voice.sh`
downloads that from the same commit and checks it.

After moving to another commit, change it here, in `build.sh` and in
`setup-voice.sh`, with the models' checksums there, and `VERSION` in
`tiny_asr.py` if `tinyasr_version()` has changed.
