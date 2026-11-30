# Changelog

All notable changes are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [1.0.0] - 2026-11-30

First public version.

### Added

- `linux/tapecap.py`: unattended recorder. Starts when the camera plays, ends a tape after
  90 seconds of blue screen, trims the blue part, checks each tape (missing frames, sound
  length and level) and writes a `.json` report and a line in `log.txt`.
- Interlaced H.264 (CRF 18) with lossless FLAC sound by default, lossless FFV1 as an option.
- `view` command: a copy for watching at 50 frames per second, 4:3, sound on both speakers.
- PAL (tested) and NTSC (not yet tested on a real tape), composite or S-Video input.
- Saving in the background, a disk guard, retry when the grabber disappears, and a
  crash-restart loop in `start-recorder.sh`.
- `linux/install.sh`: installs the tools and checks the grabber's driver and firmware.
- `windows-vm/`: builds an Ubuntu virtual machine in Hyper-V with only built-in Windows tools
  (it unpacks Ubuntu's qcow2 disk image itself, no qemu-img needed),
  for the grabber over usbipd-win (picture only, no sound).
- Tests for the recorder (fake PAL and NTSC tapes) and the Windows scripts, run on every push.

[1.0.0]: https://github.com/hasanhhg/project-vhs-to-digital/releases/tag/v1.0.0
