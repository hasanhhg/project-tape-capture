# tape-capture

Digitize old camcorder tapes (Video8, Hi8, VHS) with a cheap USB video grabber and a Linux
computer, without sitting next to it.

Press play on the camera. The recorder starts by itself, notices when the tape has ended,
cuts off the blue screen, checks the file for missing frames and missing sound, and is ready
for the next tape straight away. Swap the cassette, press play, walk away.

## What you get

- **One file per tape** in `~/tapes/done/`: the picture exactly as the tape holds it (720x576,
  interlaced, PAL), high-quality H.264 video and lossless FLAC sound in an `.mkv` file. About
  4 GB per hour of tape.
- **A check per tape**: a `.json` report next to each file and one line in `~/tapes/log.txt`
  with the length, missing frames and the sound level per channel. "OK" or "CHECK: ...".
- **A copy for watching** if you want one: an `.mp4` that plays everywhere, smooth 50 frames
  per second, the right 4:3 shape, sound on both speakers.

## Tested with

| Part | What |
|---|---|
| Grabber | Envivo "VHS to DVD Maker" **ENV-1335** (USB id `1d19:6108`, Conexant cx231xx chip). Linux calls it "Pixelview Xcapture USB". The same design is sold under other names, for example Bauhn DVD Maker DK8723. |
| Camera | Sony Handycam (Video8) with a yellow VIDEO jack and one (mono) AUDIO jack |
| Tapes | PAL Video8 and Hi8 cassettes, 60 to 100 minutes, recorded in SP and LP |
| Computer | A small Intel mini PC with Ubuntu (Linux kernel 7.0) and ffmpeg 8 |

Many hours of tape were recorded this way, unattended. Other grabbers with the cx231xx chip
(such as the Hauppauge USB-Live2) should work too. NTSC is supported in the code, but nobody
has tried it with a real NTSC tape yet: please report how it goes.

## Pick your route

| Route | Picture | Sound | Status |
|---|---|---|---|
| **1. A Linux computer** (recommended) | yes | yes | Works, used for many tapes |
| 2. Any PC started from an Ubuntu USB stick | should | should | Not tested |
| 3. Windows with a Hyper-V virtual machine | yes | **no** | Experimental, picture only |

**Why not plain Windows?** This grabber has no working driver for Windows 10 or 11. Its CD
driver is for Windows XP to 8. A Hauppauge driver forced onto it (same chip) crashed Windows
with a blue screen, and Conexant's own 2013 driver is blocked by Windows 11's Memory integrity
protection. Linux has the right driver built in.

---

## Route 1: a Linux computer

### What you need

- A computer with **Ubuntu 24.04 or newer** (or Debian) that can stand next to the camera.
  An old laptop or mini PC is enough: recording uses about one processor core.
- Free disk space: about **4 GB per hour** of tape, plus 15 GB to spare.
- The camera on its power adapter (not the battery), switched to **VTR / PLAYER**.

### 1. Connect the cables

- Camera **VIDEO** (yellow) to the grabber's yellow plug.
- Camera **AUDIO** to the grabber's white or red plug. A camcorder with one audio jack is mono,
  so sound on only one channel is normal; the viewing copy puts it on both speakers.
- The grabber into a USB port of the Linux computer.

### 2. Install

Open a terminal on the Linux computer:

```sh
git clone https://github.com/hasanhhg/project-tape-capture.git
cd project-tape-capture/linux
./install.sh
```

No `git`? Download the ZIP from the green **Code** button on GitHub and unpack it instead.

`install.sh` installs ffmpeg and the video tools, gives you access to the video and sound
devices, and checks that your Linux version has the driver and firmware for the grabber.
**Log out and back in once** afterwards.

### 3. Check that the grabber is seen

```sh
python3 tapecap.py probe
```

You should see something like `video: /dev/video0` and `audio: hw:CARD=Cx231xxAudio,DEV=0`,
then `PAL` and `720/576`.

### 4. Make a 20-second test

Press play **on the camera**, then:

```sh
python3 tapecap.py test 20
```

It records 20 seconds into `~/tapes/tests/` and prints a report. Look at
`peak_db_per_channel`: one channel somewhere between -20 and 0 means the sound arrives. Below
-50 means no sound: check the audio cable. Open the test file in VLC to see the picture.

### 5. Record your tapes

```sh
./start-recorder.sh
```

Then, for every tape:

1. Fast-forward the tape to the end and rewind it once (loosens old tape).
2. Press play on the camera. Recording starts by itself, including the 2 seconds before the
   first picture.
3. When the camera shows its blue screen for 90 seconds (tape finished), the tape is saved in
   the background: cut, checked, logged. The recorder is ready for the next tape at once.
4. Swap the cassette and go back to 1.

Useful while it runs:

```sh
python3 tapecap.py status   # what it is doing now, and the last tapes
python3 tapecap.py stop     # stop cleanly (saves the tape in progress first)
```

Where everything goes:

| Path | What |
|---|---|
| `~/tapes/done/tape_<date>_<time>.mkv` | finished tapes |
| `~/tapes/done/tape_<date>_<time>.json` | the check report of that tape |
| `~/tapes/log.txt` | one line per tape: length, frames, size, OK or CHECK |
| `~/tapes/raw/` | the recording in progress (do not touch) |
| `~/tapes/run.log` | what the recorder said, for when something goes wrong |

Rename each finished file after the label on its cassette.

### 6. Make a copy for watching (optional)

```sh
python3 tapecap.py view ~/tapes/done/tape_2026-01-01_10-00-00.mkv
```

This writes `..._view.mp4` next to it. It is slow on a small computer (about as long as the
tape, or longer), so you may prefer to run it on a faster computer that has Python and ffmpeg.
Do not run it on the recording computer while a tape is being recorded.

### Settings

Set them in front of the command, for example
`TAPECAP_DIR=/media/me/bigdisk/tapes ./start-recorder.sh`.

| Setting | Default | What it does |
|---|---|---|
| `TAPECAP_DIR` | `~/tapes` | where all files go (an external disk is fine) |
| `TAPECAP_STOP_AFTER` | `90` | seconds of blue screen before a tape counts as finished |
| `TAPECAP_MIN_FREE_GB` | `10` | recording stops cleanly when less disk space is free |
| `TAPECAP_STANDARD` | `pal` | `ntsc` for American and Japanese tapes (not tested yet) |
| `TAPECAP_INPUT` | `0` | `0` = yellow composite plug, `1` = S-Video (sharper, if your camera has it) |
| `TAPECAP_LOSSLESS` | off | `1` = lossless FFV1 video and PCM sound, about 26 GB per hour |
| `TAPECAP_AUDIO_OFFSET` | `0` | seconds to shift the sound if a clap test shows it is early or late |
| `TAPECAP_VIDEO`, `TAPECAP_AUDIO` | found by itself | force a device, for example `/dev/video2` and `hw:CARD=Cx231xxAudio,DEV=0` |
| `TAPECAP_FAKE` | off | `1` = record a generated test picture instead of the grabber, to try it all without a camera |

### Reading the check

- **frames_missing**: old tapes lose a frame now and then, mostly at scene changes and blank
  bits. About 1 in 200 to 1 in 800 frames is normal. To find out whether the tape or the
  computer is to blame, play the same part twice: if the missing frames come back at the same
  places, it is the tape.
- **sound_minus_picture_s**: how much longer the sound is than the picture. Should be close
  to 0.
- **peak_db_per_channel**: the loudest moment per channel. Around -20 to 0 is fine. Below -50
  on both channels means the tape was recorded without sound (or a cable was loose).
- A line with **CHECK** in `log.txt` means: look at that tape. "frames missing" alone is
  usually the tape and nothing to worry about; "no sound" always needs a look.

### Tips for old tapes

- A Hi8 cassette plays in a Video8 camera only if it was recorded in Video8 mode. If you see
  snow or a black-and-white picture, it needs a Hi8 camera or deck.
- Lengths written on the label are often wrong, and LP (long play) doubles the time. Plan
  disk space for the longest case.
- Keep the copies on two disks once you are happy with them. Old tapes do not like being
  played again and again.

### Troubleshooting

| Problem | What to do |
|---|---|
| `grabber not found` | Run `python3 tapecap.py probe` and `lsusb`. Unplug and replug the grabber. Run `./install.sh` again: it says if your Linux lacks the driver or firmware. |
| Picture but no sound | Check the camera AUDIO cable on both ends. Look at `peak_db_per_channel` in a 20-second test. Try another tape: some tapes were recorded without sound. |
| Recording never starts | The camera must really be playing (VTR / PLAYER mode, tape in, play pressed on the camera). |
| Recording never stops | The recorder waits for the camera's **blue** screen. If the end of a tape is blank and the camera shows snow, it keeps recording until the camera stops at the very end (then blue). Nothing is lost, the file just has a snowy tail. If your camera shows black instead of blue when idle, stop each tape with `python3 tapecap.py stop`. |
| Lots of missing frames in one spot | Replay that part: same places again means the tape. Do not run heavy programs on the recording computer during a tape. |
| The computer restarted | The recorder does not start by itself after a restart: run `./start-recorder.sh` again. The tape that was playing is cut at that point; record it again. |
| Need to restart the recorder | Only between tapes: `python3 tapecap.py stop`, wait until `status` says stopped, then `./start-recorder.sh`. A stop in the middle of a tape splits it in two. |
| Disk full | Recording stops by itself below `TAPECAP_MIN_FREE_GB`. Move the finished tapes elsewhere and start again. |

---

## Route 2: any PC started from an Ubuntu USB stick (not tested)

No Linux computer? You can start almost any PC from a USB stick with Ubuntu, without
touching Windows. Untested, but it uses the same Linux driver as route 1.

1. Download the Ubuntu Desktop ISO from ubuntu.com and put it on a USB stick of 8 GB or more
   with [Rufus](https://rufus.ie) or [balenaEtcher](https://etcher.balena.io).
2. Start the PC from the stick and pick **Try Ubuntu**. Connect to Wi-Fi.
3. Plug in an external disk for the recordings (the stick has no room).
4. Open a terminal and run:

   ```sh
   sudo add-apt-repository -y universe
   sudo apt-get update && sudo apt-get install -y git ffmpeg v4l-utils alsa-utils
   git clone https://github.com/hasanhhg/project-tape-capture.git
   cd project-tape-capture/linux
   TAPECAP_DIR=/media/ubuntu/<your disk>/tapes ./start-recorder.sh
   ```

Everything in the live session is gone after a restart, except what is on the external disk.

---

## Route 3: Windows with a Hyper-V virtual machine (picture only, NO sound)

This builds an Ubuntu virtual machine on Windows and passes the grabber into it over the
network with [usbipd-win](https://github.com/dorssel/usbipd-win). **With the Envivo grabber
the picture works but the sound does not**, so this route cannot record tapes yet. It is here
for people who want to experiment, or to find the fix for the sound.

What was found:

- In the driver's normal (isochronous) mode the VM receives **no frames at all**. This matches
  usbipd-win issue [#530](https://github.com/dorssel/usbipd-win/issues/530).
- In bulk mode (the VM is set up that way) the picture works: 125 of 125 frames, none missing.
- The sound gives "read error: Input/output error" in both modes, and starting the sound also
  stalls the picture. The cause was not found.

### What you need

- Windows 10 or 11 **Pro, Enterprise or Education** (Home has no Hyper-V).
- About 12 GB free disk space while it builds, and an internet connection.

### Steps

1. **Turn on Hyper-V.** Open PowerShell as administrator and run the line below, then restart:

   ```powershell
   Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All
   ```

2. **Install usbipd-win:** `winget install usbipd`
3. **Download this project** (green Code button, Download ZIP) and unpack it.
4. **Build the VM.** Open PowerShell (as administrator, or as a member of the "Hyper-V
   Administrators" group) in the `windows-vm` folder. First a dry run, which only checks and
   shows the steps:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\build-tapevm.ps1 -DryRun
   ```

   Then the real build:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\build-tapevm.ps1
   ```

   It downloads the official Ubuntu 26.04 cloud image (about 0.8 GB, checked against Ubuntu's
   SHA256 list), turns it into a Hyper-V disk with only built-in Windows tools, creates an SSH
   key for you (`~\.ssh\tapevm_ed25519`), creates the VM and waits until its first boot has
   installed ffmpeg and the drivers (often 5 to 15 minutes).
5. **Share the grabber** (PowerShell as administrator):

   ```powershell
   usbipd list
   usbipd bind --busid 1-2
   ```

   Use the BUSID that `usbipd list` shows for the grabber ("Video Grabber", `1d19:6108`).
6. **Log in and attach it:**

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\connect-tapevm.ps1
   ```

   Then, inside the VM: `attach-grabber 1-2`
7. **Test the picture** inside the VM:

   ```sh
   ffmpeg -f v4l2 -standard PAL -video_size 720x576 -i /dev/video0 -t 10 test.mkv
   ```

8. **When you are done**, stop sharing (as administrator): `usbipd unbind --busid 1-2`.
   While a device is bound, usbipd offers it on TCP port 3240 to your whole network.

Build options: `-Name` (default `tapevm`), `-Folder` (default `~\Hyper-V\<name>`), `-DiskGB`
(40), `-MemoryGB` (4), `-Cpus` (4), `-Switch` (`Default Switch`), `-UbuntuVersion` (26.04),
`-UserName` (`capture`), `-SshKey`, `-DryRun`.

Good to know:

- There is no password login in the VM, only SSH with the key. `connect-tapevm.ps1` finds the
  VM's address by itself (it changes with every start).
- A stuck video stream can hang the driver so the VM cannot restart itself. Then:
  `Stop-VM -Name tapevm -TurnOff`.
- To remove everything: `Stop-VM -Name tapevm -TurnOff`, `Remove-VM -Name tapevm -Force`, and
  delete the folder `~\Hyper-V\tapevm`.

---

## Why it works this way

- **It records all the time and cuts afterwards.** So the first second of a tape is never
  lost. Only the blue part before and after the picture is thrown away (2 seconds are kept).
- **Only blue counts as "no tape".** A dark scene keeps recording.
- **Picture and sound keep their own capture-time clocks**, so a missing frame never shifts the
  sound out of sync.
- **H.264 at CRF 18 plus lossless FLAC sound** looks the same as the tape and needs about
  4 GB per hour. A fully lossless copy (FFV1) is about 26 GB per hour; it is one setting away
  if you want it.
- **The master stays interlaced**, exactly like the tape. The viewing copy turns the two
  half-pictures into 50 smooth frames per second.
- **Tapes are saved in the background**, so the next tape can start right away and a long
  blank stretch in the middle of a tape never loses what comes after it.
- **A disk guard** stops recording before the disk is full.
- **No system service.** A restart in the middle of a tape loses that tape anyway, so
  `start-recorder.sh` is simple: it only restarts the recorder if it ever crashes.

## Credits

- The Linux `cx231xx` driver, and the people who added this grabber to it.
- [TapeShift](https://github.com/KernelGhost/TapeShift), for the capture settings of this exact
  grabber (field order, sound device, format).
- [usbipd-win](https://github.com/dorssel/usbipd-win) for USB in the virtual machine.
- [FFmpeg](https://ffmpeg.org), which does all the real work.

## License

MIT, see [LICENSE](LICENSE).
