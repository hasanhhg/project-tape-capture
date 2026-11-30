# tape-capture

## Handover, read this first

Updated: 2026-11-30, Claude

- Done: first public release: Linux recorder, install script, Hyper-V VM build script, README.
- Busy: nothing.
- Next: nothing planned; answer issues if people open them.
- Watch: this repo is public, so check every change for personal details before pushing.

## Rules for this repo

- **Public repo.** Never commit names, home or VPN IP addresses, host names, user names, paths
  with a user name, SSH keys, passwords, or anything about whose tapes these are (titles,
  dates, places, people). Read the whole diff for that before every push.
- Never commit recordings, disk images (`.vhdx`, `.img`, `.iso`) or keys: `.gitignore` blocks
  the usual ones.
- Keep it usable by non-developers: plain words in the README, every step a command they can
  paste.
- Pure ASCII in `.ps1` files: Windows PowerShell 5.1 reads a file without BOM as ANSI.
- Test the recorder without a grabber: `TAPECAP_FAKE=1 TAPECAP_STOP_AFTER=5 python3 tapecap.py run --once`
  (also once with `TAPECAP_STANDARD=ntsc`). Test the VM script with `-DryRun`.
