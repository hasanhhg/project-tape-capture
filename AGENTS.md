# VHS to Digital

## Handover, read this first

Updated: 2026-11-30, Claude

- Done: renamed to VHS to Digital (old repo links redirect); release v1.0.0 out; CI green.
- Busy: nothing.
- Next: answer issues and hardware reports; add reports to the README hardware list.
- Watch: the fixed VM disk has not been boot-tested yet. Public repo: no personal details.

## Rules for this repo

- **Public repo.** Never commit names, home or VPN IP addresses, host names, user names, paths
  with a user name, SSH keys, passwords, or anything about whose tapes these are (titles,
  dates, places, people). Read the whole diff for that before every push.
- Never commit recordings, disk images (`.vhdx`, `.img`, `.iso`) or keys: `.gitignore` blocks
  the usual ones.
- Keep it usable by non-developers: plain words in the README, every step a command they can
  paste.
- Pure ASCII in `.ps1` files: Windows PowerShell 5.1 reads a file without BOM as ANSI.
- Tests: `python3 -m pytest tests/` (records fake PAL and NTSC tapes, needs Linux + ffmpeg) and
  `tests\test-windows-vm.ps1`. GitHub Actions (`.github/workflows/tests.yml`) runs both plus
  shellcheck, PSScriptAnalyzer and a cloud-init schema check on every push: keep it green.
- Test the VM script with `-DryRun`. `build-tapevm.ps1` can be dot-sourced for its functions only.
- Releases: version in `tapecap.py` (`__version__`) and `CHANGELOG.md`. Tag and publish a
  GitHub release only when the owner says "release".
