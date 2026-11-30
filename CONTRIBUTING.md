# Contributing

Thank you for helping. Every report makes this easier for the next person with a box of
old tapes.

## The most useful things you can do

1. **Report your hardware.** Did it work with your grabber, camera or VHS player? Open a
   [hardware report](https://github.com/hasanhhg/project-vhs-to-digital/issues/new?template=hardware_report.yml), also when it did *not*
   work. These reports build the compatibility list in the README.
2. **Report a bug.** Use the [bug report](https://github.com/hasanhhg/project-vhs-to-digital/issues/new?template=bug_report.yml) form and
   paste the output it asks for.
3. **Improve the README.** If a step confused you, it will confuse others. Small fixes are
   very welcome.
4. **Fix the sound in the Windows virtual machine** (route C). See the README for what is
   known so far.

Questions go to [Discussions](https://github.com/hasanhhg/project-vhs-to-digital/discussions), not issues.

## Privacy first

Tapes are often family memories. Never attach your recordings, screenshots of people, or
names to an issue. The text output of `python3 tapecap.py probe`, the `.json` report and
lines from `log.txt` or `run.log` are enough.

## Trying changes without a camera

`tapecap.py` has a built-in fake tape (6 seconds of blue, 12 seconds of test picture, then
blue), so you can test everything on any Linux computer with ffmpeg:

```sh
cd linux
TAPECAP_FAKE=1 TAPECAP_STOP_AFTER=5 TAPECAP_DIR=/tmp/tapes-test TAPECAP_MIN_FREE_GB=0 \
    python3 tapecap.py run --once
```

## Running the tests

```sh
pip install pytest
python3 -m pytest -v tests/                       # Linux, needs ffmpeg
powershell -File tests\test-windows-vm.ps1        # Windows
```

The same tests run automatically on GitHub for every push and pull request.

## Pull requests

- Keep each pull request about one thing, and say how you tested it: the fake tape, a real
  tape, or both.
- Keep the README in plain words. Every step should be a command people can paste.
- Python: standard library only, so there is nothing to install besides ffmpeg.
- PowerShell: plain ASCII only, and it must run on Windows PowerShell 5.1 (Windows'
  built-in PowerShell), not only PowerShell 7.
- Shell scripts: POSIX `sh`, checked with `shellcheck`.

By contributing you agree that your work is released under the [MIT license](LICENSE), and
you follow the [code of conduct](CODE_OF_CONDUCT.md).
