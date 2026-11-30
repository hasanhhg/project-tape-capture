# VHS to Digital

[![tests](https://github.com/hasanhhg/project-vhs-to-digital/actions/workflows/tests.yml/badge.svg)](https://github.com/hasanhhg/project-vhs-to-digital/actions/workflows/tests.yml)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![platform: Linux](https://img.shields.io/badge/platform-Linux-informational)
![tapes: VHS, Video8, Hi8](https://img.shields.io/badge/tapes-VHS%20%7C%20Video8%20%7C%20Hi8-orange)

**Turn old VHS, Video8 and Hi8 tapes into digital files, without babysitting them.**

Connect the VCR or camcorder to a cheap USB video grabber, plug the grabber into a Linux
computer, and press play. The recorder starts by itself, notices when the tape has ended, trims the empty
blue screen, checks the result, and is ready for the next tape straight away.

![The recorder starts, catches a tape when the camera plays, and saves it with a check line](docs/demo.svg)

```mermaid
flowchart LR
    A["Camcorder<br/>plays the tape"] -- "video + audio cable" --> B["USB grabber<br/>Envivo ENV-1335"]
    B -- USB --> C["Linux computer<br/>tapecap.py"]
    C --> D["One file per tape<br/>+ a check report"]
```

## Contents

1. [Why this exists](#why-this-exists)
2. [What you get](#what-you-get)
3. [What you need](#what-you-need)
4. [Compatible hardware](#compatible-hardware)
5. [Choose your route](#choose-your-route)
6. [Quick start on Linux](#quick-start-on-linux)
7. [Recording your tapes](#recording-your-tapes)
8. [Checking the results](#checking-the-results)
9. [Settings](#settings)
10. [Troubleshooting](#troubleshooting)
11. [Other routes: USB stick and Windows](#other-routes)
12. [How it works](#how-it-works)
13. [Contributing](#contributing)
14. [Credits and license](#credits-and-license)

---

## Why this exists

This project started with a box of old family Video8 tapes and a camcorder that could still
play them. Tapes fade a little more every year, so the goal was clear: copy every tape to a
file, in the best quality the tape holds, without spending days sitting next to the camera.

That turned out to be harder than it sounds. This is what was tried, in order:

| # | What was tried | Result |
|---|---|---|
| 1 | A cheap USB stick ("AV to USB2.0") with OBS on Windows | Works, but the stick shrinks the picture to 720x480, compresses every frame and records only 25 motion steps per second instead of 50. Fine for a quick look, not for keeping. |
| 2 | A better grabber: the Envivo ENV-1335, which delivers real PAL 720x576 | No driver for Windows 10 or 11. The box mentions a driver CD for Windows XP to 8, and the distributor's website has no download. |
| 3 | Forcing a Hauppauge driver onto it (same Conexant chip) | It installed and even showed a picture, then crashed Windows with a blue screen. Not safe for a 90-minute recording. |
| 4 | Conexant's own generic driver from 2013 | Blocked by Windows 11's Memory integrity protection. Switching that protection off was not worth it. |
| 5 | Linux inside Windows (a Hyper-V virtual machine, USB passed through with usbipd-win) | The picture works. The sound does not, and no fix was found. |
| 6 | **A small Linux computer next to the camera** | **Works.** Linux has the driver for this grabber built in. Picture and sound, full PAL quality. |

The last step needed one more piece: a recorder that runs on its own. Tapes are long, LP
tapes run up to three hours, and old tapes have blank stretches in the middle. So
`tapecap.py` was written to watch the picture, record whole tapes unattended, and check every
file afterwards. With it, a whole box of tapes was recorded at about 4 GB per hour, with a
report for every tape.

Everything learned on the way is in this repository, so the next person can skip straight
to step 6.

## What you get

- **One file per tape.** The picture exactly as the tape holds it (720x576, interlaced),
  high-quality H.264 video and lossless FLAC sound in an `.mkv` file. About 4 GB per hour.
- **A check for every tape.** Length, missing frames and sound level per channel, in a
  `.json` report and one line in `log.txt`, marked "OK" or "CHECK".
- **A copy for watching,** if you want one. An `.mp4` that plays everywhere: smooth 50
  frames per second, the right 4:3 shape, sound on both speakers.
- **Nothing lost at the start.** Recording runs all the time; only the blue screen before
  and after the picture is thrown away.

## What you need

| Part | Tested with | Notes |
|---|---|---|
| VCR or camcorder | Sony Handycam (Video8), PAL | Needs a yellow VIDEO output and an AUDIO output. A VHS player connects the same way, through the same plugs, but has not been tested yet: please send a hardware report if you try one. |
| USB grabber | Envivo "VHS to DVD Maker" **ENV-1335** (USB id `1d19:6108`) | Conexant cx231xx chip. Also sold under other names, for example Bauhn DVD Maker DK8723. Other cx231xx grabbers (Hauppauge USB-Live2) should work. |
| Computer | Small Intel mini PC, Ubuntu with Linux kernel 7.0, ffmpeg 8 | Ubuntu 24.04 or newer, or Debian. An old laptop is enough: recording uses about one processor core. |
| Disk space | | About **4 GB per hour** of tape, plus 15 GB spare. An external disk is fine. |
| Tapes | Video8 and Hi8, 60 to 100 minutes, SP and LP | |

> [!NOTE]
> NTSC tapes (America, Japan) are supported in the code but have not been tested with a real
> NTSC tape yet. If you try it, please open an issue and say how it went.

## Compatible hardware

| Grabber | USB id | Picture | Sound | Status |
|---|---|:---:|:---:|---|
| Envivo ENV-1335 "VHS to DVD Maker" | `1d19:6108` | yes | yes | Tested, many full tapes |
| Bauhn DVD Maker DK8723 | `1d19:6108` | expected | expected | Same design as the Envivo, not tested |
| Hauppauge USB-Live2 | `2040:c200` | expected | expected | Same chip family and driver settings, not tested |
| Cheap "AV to USB2.0" sticks (MacroSilicon) | `534d:0021` | no | no | Not supported: they compress the picture to 720x480 MJPEG |

Run `lsusb` on Linux to see the USB id of your grabber. Tried a grabber, camera or player?
Please [send a hardware report](https://github.com/hasanhhg/project-vhs-to-digital/issues/new?template=hardware_report.yml),
also when it did not work. Every report goes into this list.

## Choose your route

| Route | Picture | Sound | Status |
|---|:---:|:---:|---|
| **A. A Linux computer** (recommended) | yes | yes | Works, used for a whole box of tapes |
| B. Any PC started from an Ubuntu USB stick | yes | yes | Should work, not tested |
| C. Windows with a Hyper-V virtual machine | yes | **no** | Experimental, picture only |

The rest of this page follows route A. Routes B and C are described [further down](#other-routes).

---

## Quick start on Linux

### Step 1. Connect the cables

1. Camera **VIDEO** (yellow) to the grabber's yellow plug.
2. Camera **AUDIO** to the grabber's white or red plug.
3. The grabber into a USB port of the Linux computer.
4. Put the camera on its power adapter (not the battery) and switch it to **VTR / PLAYER**.

> [!TIP]
> Most camcorders have mono sound, so the recording has sound on one channel only. That is
> normal. The viewing copy puts it on both speakers.

### Step 2. Install

Open a terminal on the Linux computer and run:

```sh
git clone https://github.com/hasanhhg/project-vhs-to-digital.git
cd project-vhs-to-digital/linux
./install.sh
```

No `git`? Use the green **Code** button on GitHub, choose **Download ZIP**, and unpack it.

`install.sh` installs ffmpeg and the video tools, gives you access to the video and sound
devices, and checks that your Linux version has the driver and firmware for the grabber.
When it is done, **log out and back in once**.

### Step 3. Check that the grabber is found

```sh
python3 tapecap.py probe
```

You should see something like:

```text
video: /dev/video0
audio: hw:CARD=Cx231xxAudio,DEV=0
```

followed by `PAL` and `720/576`.

### Step 4. Make a 20-second test

Press play **on the camera**, then run:

```sh
python3 tapecap.py test 20
```

It records 20 seconds into `~/tapes/tests/` and prints a report. Check two things:

- **Sound:** in `peak_db_per_channel`, one channel should be between -20 and 0. Below -50
  means no sound arrives: check the audio cable.
- **Picture:** open the test file in VLC.

If both look right, you are ready.

---

## Recording your tapes

Start the recorder once:

```sh
./start-recorder.sh
```

Then, for every tape:

1. **Prepare the tape.** Fast-forward to the end and rewind once. This loosens old tape.
2. **Press play on the camera.** Recording starts by itself.
3. **Walk away.** When the camera shows its blue screen for 90 seconds, the tape counts as
   finished. It is trimmed, checked and saved in the background, and the recorder is ready
   for the next tape at once.
4. **Swap the cassette** and start again at 1.

While it runs:

| Command | What it does |
|---|---|
| `python3 tapecap.py status` | Shows what the recorder is doing and the last finished tapes |
| `python3 tapecap.py stop` | Stops cleanly. The tape in progress is saved first. |
| `python3 tapecap.py view <file>` | Makes a copy for watching (see below) |

### Where the files go

| Path | Contents |
|---|---|
| `~/tapes/done/tape_<date>_<time>.mkv` | The finished tapes. Rename each one after the label on its cassette. |
| `~/tapes/done/tape_<date>_<time>.json` | The check report of that tape |
| `~/tapes/log.txt` | One line per tape: length, frames, size, OK or CHECK |
| `~/tapes/raw/` | The recording in progress. Do not touch. |
| `~/tapes/run.log` | Messages from the recorder, useful when something goes wrong |

### Making a copy for watching

```sh
python3 tapecap.py view ~/tapes/done/tape_2026-01-01_10-00-00.mkv
```

This writes `tape_2026-01-01_10-00-00_view.mp4` next to the original. It takes about as long
as the tape itself on a small computer, so run it on a faster machine if you have one, and
never on the recording computer while a tape is playing.

### Tips for old tapes

- A **Hi8** cassette plays in a Video8 camera only if it was recorded in Video8 mode. If you
  see snow or a black-and-white picture, you need a Hi8 camera or deck.
- **Lengths on labels are often wrong,** and LP (long play) doubles the time. Plan disk space
  for the longest case.
- **Keep two copies** of the finished files, on two disks. Old tapes do not like being played
  again and again.

---

## Checking the results

Every tape gets a line in `log.txt` like this:

```text
2026-01-01 11:30  tape_2026-01-01_10-00-00.mkv  1:28:04  131960 frames  6.1 GB  CHECK: 140 frames missing in 131 places
```

"CHECK" means: take a look. What the report fields mean:

| Field | Normal value | What it tells you |
|---|---|---|
| `frames_missing` | about 1 in 200 to 1 in 800 frames | Old tapes lose a frame now and then, mostly at scene changes and blank bits. Usually the tape, not the computer. |
| `sound_minus_picture_s` | close to 0 | How much longer the sound is than the picture |
| `peak_db_per_channel` | -20 to 0 on one channel | Below -50 on all channels means no sound was recorded |
| `longest_step_ms` | 80 or less | The longest jump between two frames |

> [!TIP]
> To find out whether missing frames come from the tape or the computer, play the same part
> twice. If the gaps come back at the same places, it is the tape.

---

## Settings

Settings are optional. Put them in front of the command, for example:

```sh
TAPECAP_DIR=/media/me/bigdisk/tapes ./start-recorder.sh
```

| Setting | Default | What it does |
|---|---|---|
| `TAPECAP_DIR` | `~/tapes` | Where all files go (an external disk is fine) |
| `TAPECAP_STOP_AFTER` | `90` | Seconds of blue screen before a tape counts as finished |
| `TAPECAP_MIN_FREE_GB` | `10` | Recording stops cleanly when less disk space is free |
| `TAPECAP_STANDARD` | `pal` | `ntsc` for American and Japanese tapes (not tested yet) |
| `TAPECAP_INPUT` | `0` | `0` = yellow composite plug, `1` = S-Video (sharper, if your camera has it) |
| `TAPECAP_LOSSLESS` | off | `1` = lossless FFV1 video and PCM sound, about 26 GB per hour |
| `TAPECAP_AUDIO_OFFSET` | `0` | Seconds to shift the sound if a clap test shows it is early or late |
| `TAPECAP_VIDEO`, `TAPECAP_AUDIO` | found automatically | Force a device, for example `/dev/video2` and `hw:CARD=Cx231xxAudio,DEV=0` |
| `TAPECAP_FAKE` | off | `1` = record a generated test picture, to try everything without a camera |

---

## Troubleshooting

| Problem | What to do |
|---|---|
| **`grabber not found`** | Run `python3 tapecap.py probe` and `lsusb`. Unplug and replug the grabber. Run `./install.sh` again: it tells you if the driver or firmware is missing. |
| **Picture but no sound** | Check the AUDIO cable at both ends. Make a 20-second test and look at `peak_db_per_channel`. Try another tape: some tapes were recorded without sound. |
| **Recording never starts** | The camera must really be playing: VTR / PLAYER mode, tape in, play pressed on the camera itself. |
| **Recording never stops** | The recorder waits for the camera's **blue** screen. If a tape ends in blank tape and the camera shows snow, recording continues until the camera stops at the very end. Nothing is lost; the file just has a snowy tail. If your camera shows black instead of blue when idle, end each tape with `python3 tapecap.py stop`. |
| **Many missing frames in one spot** | Replay that part. Gaps at the same places mean the tape. Avoid heavy programs on the recording computer during a tape. |
| **The computer restarted** | The recorder does not start by itself. Run `./start-recorder.sh` again and record the interrupted tape again. |
| **You need to restart the recorder** | Only between tapes: `python3 tapecap.py stop`, wait until `status` says stopped, then `./start-recorder.sh`. Stopping in the middle splits a tape in two. |
| **Disk full** | Recording stops by itself before the disk fills up. Move the finished tapes elsewhere and start again. |

---

## Other routes

### Route B: any PC started from an Ubuntu USB stick (not tested)

No Linux computer? Almost any PC can start Ubuntu from a USB stick without touching Windows.
This uses the same Linux driver as route A, but it has not been tested.

1. Download **Ubuntu Desktop** from ubuntu.com and put it on a USB stick of 8 GB or more with
   [Rufus](https://rufus.ie) or [balenaEtcher](https://etcher.balena.io).
2. Start the PC from the stick, choose **Try Ubuntu**, and connect to Wi-Fi.
3. Plug in an external disk for the recordings.
4. Open a terminal and run:

   ```sh
   sudo add-apt-repository -y universe
   sudo apt-get update && sudo apt-get install -y git ffmpeg v4l-utils alsa-utils
   git clone https://github.com/hasanhhg/project-vhs-to-digital.git
   cd project-vhs-to-digital/linux
   TAPECAP_DIR="/media/ubuntu/<your disk>/tapes" ./start-recorder.sh
   ```

> [!WARNING]
> A live USB session forgets everything when the PC restarts. Only the files on the external
> disk are kept.

### Route C: Windows with a Hyper-V virtual machine (picture only)

> [!WARNING]
> With the Envivo grabber this route gives **picture but no sound**, so it cannot record
> tapes yet. It is included for people who want to experiment, or to find the fix.

This route builds an Ubuntu virtual machine on Windows and passes the grabber into it with
[usbipd-win](https://github.com/dorssel/usbipd-win). What was found:

- In the driver's normal (isochronous) mode the virtual machine receives **no frames at all**.
  This matches usbipd-win issue [#530](https://github.com/dorssel/usbipd-win/issues/530).
- In bulk mode, which this setup uses, the picture works: 125 of 125 frames, none missing.
- The sound fails with "read error: Input/output error" in both modes, and starting it also
  stalls the picture. The cause was not found.

**You need** Windows 10 or 11 **Pro, Enterprise or Education** (Home has no Hyper-V), about
12 GB of free disk space while it builds, and an internet connection.

1. **Turn on Hyper-V.** Open PowerShell as administrator, run this, then restart:

   ```powershell
   Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All
   ```

2. **Install usbipd-win:**

   ```powershell
   winget install usbipd
   ```

3. **Download this project** (green Code button, Download ZIP) and unpack it.

4. **Build the virtual machine.** Open PowerShell in the `windows-vm` folder, as administrator
   or as a member of the "Hyper-V Administrators" group. First a dry run, which only checks
   and shows the steps:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\build-tapevm.ps1 -DryRun
   ```

   Then the real build:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\build-tapevm.ps1
   ```

   The script downloads the official Ubuntu 26.04 cloud image (about 0.9 GB, checked against
   Ubuntu's SHA256 list), turns it into a Hyper-V disk using only tools built into Windows,
   creates an SSH key for you, creates the virtual machine and waits for its first boot (often
   5 to 15 minutes).

5. **Share the grabber** (PowerShell as administrator). Use the BUSID that `usbipd list` shows
   for "Video Grabber" (`1d19:6108`):

   ```powershell
   usbipd list
   usbipd bind --busid 1-2
   ```

6. **Log in and attach the grabber:**

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\connect-tapevm.ps1
   ```

   Then, inside the virtual machine:

   ```sh
   attach-grabber 1-2
   ffmpeg -f v4l2 -standard PAL -video_size 720x576 -i /dev/video0 -t 10 test.mkv
   ```

7. **Stop sharing when you are done** (as administrator):

   ```powershell
   usbipd unbind --busid 1-2
   ```

   While a device is bound, usbipd offers it on TCP port 3240 to your whole network.

<details>
<summary>Build options and maintenance</summary>

| Option | Default | Meaning |
|---|---|---|
| `-Name` | `tapevm` | Name of the virtual machine |
| `-Folder` | `~\Hyper-V\<name>` | Where its files go |
| `-DiskGB` | `40` | Disk size (it only takes space as it fills) |
| `-MemoryGB` | `4` | Memory |
| `-Cpus` | `4` | Processor cores |
| `-Switch` | `Default Switch` | Hyper-V network switch |
| `-UbuntuVersion` | `26.04` | Ubuntu release |
| `-UserName` | `capture` | User inside the virtual machine (never `tape`: Ubuntu reserves that name) |
| `-SshKey` | `~\.ssh\tapevm_ed25519` | SSH key, created if missing |
| `-DryRun` | off | Check and show the steps without building anything |

- There is no password login, only SSH with the key. `connect-tapevm.ps1` finds the address
  by itself; it changes with every start.
- A stuck video stream can hang the driver so the machine cannot restart itself. Then run
  `Stop-VM -Name tapevm -TurnOff`.
- To remove everything: `Stop-VM -Name tapevm -TurnOff`, then `Remove-VM -Name tapevm -Force`,
  then delete the folder `~\Hyper-V\tapevm`.

</details>

---

## How it works

```mermaid
flowchart LR
    W["Waiting<br/>blue screen"] -- picture appears --> R["Recording"]
    R -- "90 s of blue" --> S["Saving in the background<br/>trim, check, log"]
    S --> W
```

One ffmpeg process reads the grabber and writes two outputs: the master file, and a tiny
32x24-pixel preview that the script looks at twice per second to see whether a tape is
playing. The design choices behind it:

| Choice | Why |
|---|---|
| Record all the time, cut afterwards | The first second of a tape is never lost. Only the blue part is removed, keeping 2 seconds on each side. |
| Only blue means "no tape" | A dark scene keeps recording. |
| Picture and sound keep their own capture clocks | A missing frame never pushes the sound out of sync. |
| H.264 at CRF 18 with lossless FLAC sound | Looks the same as the tape at about 4 GB per hour. Fully lossless (FFV1) is about 26 GB per hour and one setting away. |
| The master stays interlaced | Exactly like the tape. The viewing copy turns the two half-pictures into 50 smooth frames per second. |
| Saving happens in the background | The next tape can start right away, and a long blank stretch in the middle of a tape never loses what comes after it. |
| A disk guard | Recording stops cleanly before the disk is full. |
| No system service | A restart in the middle of a tape loses that tape anyway. `start-recorder.sh` simply restarts the recorder if it ever crashes. |

### Repository layout

```text
linux/
  install.sh            installs the tools and checks driver and firmware
  start-recorder.sh     starts the unattended recorder in the background
  tapecap.py            the recorder: run, test, qc, view, probe, status, stop
windows-vm/
  build-tapevm.ps1      builds the Hyper-V virtual machine (route C)
  connect-tapevm.ps1    logs in to it with SSH
  cloud-init/
    user-data.template  first-boot setup of the virtual machine
tests/                  automatic tests, run on GitHub for every change
docs/                   pictures for this README
```

---

## Contributing

Help is very welcome, and you do not need to be a developer:

- **Tried it?** Send a [hardware report](https://github.com/hasanhhg/project-vhs-to-digital/issues/new?template=hardware_report.yml),
  so the [compatible hardware](#compatible-hardware) list grows.
- **Something broken?** Open a [bug report](https://github.com/hasanhhg/project-vhs-to-digital/issues/new?template=bug_report.yml).
- **A question?** Ask in [Discussions](https://github.com/hasanhhg/project-vhs-to-digital/discussions).
- **Want to change code?** Read [CONTRIBUTING.md](CONTRIBUTING.md). Everything can be tested
  without a camera, with the built-in fake tape.

Never post recordings or names in public: tapes are private memories. Security problems go
through [SECURITY.md](SECURITY.md). Changes are listed in the [CHANGELOG](CHANGELOG.md).

---

## Credits and license

- The Linux `cx231xx` driver, and the people who added this grabber to it.
- [TapeShift](https://github.com/KernelGhost/TapeShift), for the capture settings of this
  exact grabber (field order, sound device, format).
- [usbipd-win](https://github.com/dorssel/usbipd-win), for USB in the virtual machine.
- [FFmpeg](https://ffmpeg.org), which does all the real work.

Released under the MIT license, see [LICENSE](LICENSE). Issues and improvements are welcome.
