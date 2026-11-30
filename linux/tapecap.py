#!/usr/bin/env python3
"""tapecap: unattended capture of analog tapes (Video8, Hi8, VHS) on Linux with a USB grabber
built on the Conexant cx231xx chip, such as the Envivo ENV-1335 (USB id 1d19:6108).

One ffmpeg process reads the grabber (720x576 interlaced PAL, or 720x480 NTSC, plus 48 kHz
stereo sound) and writes a good-quality master: interlaced H.264 CRF 18 + FLAC sound in
Matroska, about 4 GB per hour. TAPECAP_LOSSLESS=1 writes a lossless FFV1 + PCM master instead
(about 26 GB per hour). A tiny second output (32x24 pixels, 2 per second) lets this script
watch the picture: the camera's blue screen means "no tape playing".

  run      wait for picture, record, stop STOP_AFTER s after the picture ends, cut the blue
           head and tail off (stream copy: starts on the keyframe before, at most 1 s early),
           check the file, then wait for the next tape. Nothing is lost at the start:
           recording runs all the time, the blue part is thrown away afterwards.
  test N   record N seconds as is (no trimming) and check it
  qc FILE  check a file: frames, timestamp gaps (dropped frames), sound length and level
  view FILE [OUT]  make a copy for watching: smooth 50 (or 60) frames/s, 4:3, sound on both
           sides, MP4
  probe    show what the grabber reports
  status   show what a running "run" is doing;  stop  ends it cleanly

Set TAPECAP_FAKE=1 to run against a generated test signal instead of the grabber.
"""
import argparse
import json
import os
import re
import select
import shutil
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path

__version__ = "1.0.0"
BASE =Path(os.environ.get("TAPECAP_DIR", Path.home() / "tapes"))
RAW, DONE, TESTS = BASE / "raw", BASE / "done", BASE / "tests"
STATE, STOPFLAG, LOG = BASE / "state.json", BASE / "stop", BASE / "log.txt"
FAKE = os.environ.get("TAPECAP_FAKE") == "1"
LOSSLESS = os.environ.get("TAPECAP_LOSSLESS") == "1"  # FFV1 master instead of H.264
STOP_AFTER = float(os.environ.get("TAPECAP_STOP_AFTER", 90))  # s of blue before a tape counts as ended
STANDBY_MAX = float(os.environ.get("TAPECAP_STANDBY_MAX", 1200))  # s of only blue before the raw file is recycled
AUDIO_OFFSET = os.environ.get("TAPECAP_AUDIO_OFFSET", "0")  # s added to the sound timestamps (clap test)
# Never fill the disk (the computer may run other things): recording stops below this.
MIN_FREE_GB = float(os.environ.get("TAPECAP_MIN_FREE_GB", 10))
INPUT = os.environ.get("TAPECAP_INPUT", "0")  # grabber input: 0 = composite (yellow), 1 = S-Video
STANDARD = os.environ.get("TAPECAP_STANDARD", "pal").lower()  # pal (tested) or ntsc (not tested)
if STANDARD not in ("pal", "ntsc"):
    sys.exit("TAPECAP_STANDARD must be pal or ntsc")
NTSC = STANDARD == "ntsc"
HEIGHT = 480 if NTSC else 576
RATE = "30000/1001" if NTSC else "25"
FPS = 30000 / 1001 if NTSC else 25.0
# V4L2 rule: NTSC sends the bottom field first, every other standard the top field first.
FIELD = os.environ.get("TAPECAP_FIELD_ORDER", "bff" if NTSC else "tff")
LOW = ["nice", "-n", "19"]  # saving and checking must never slow down a recording
PRE, POST = 2.0, 2.0  # s of blue kept before and after the picture
MW, MH, MFPS = 32, 24, 2  # monitor stream
FRAME = MW * MH * 3


def run(cmd, **kw):
    return subprocess.run(cmd, text=True, capture_output=True, **kw)


def say(msg):
    line = f"{time.strftime('%H:%M:%S')}  {msg}"
    print(line, flush=True)


def log(msg):
    BASE.mkdir(parents=True, exist_ok=True)
    with open(LOG, "a") as f:
        f.write(f"{time.strftime('%Y-%m-%d %H:%M')}  {msg}\n")


def free_gb():
    BASE.mkdir(parents=True, exist_ok=True)
    return shutil.disk_usage(BASE).free / 1e9


def hms(s):
    s = max(0, int(round(s)))
    return f"{s // 3600}:{s % 3600 // 60:02d}:{s % 60:02d}"


# ---------- the grabber ----------
def find_devices():
    """The grabber's video device and ALSA sound device. TAPECAP_VIDEO and TAPECAP_AUDIO override."""
    video, audio = os.environ.get("TAPECAP_VIDEO"), os.environ.get("TAPECAP_AUDIO")
    if not video:
        out = run(["v4l2-ctl", "--list-devices"]).stdout
        m = re.search(r"(?:Pixelview|Xcapture|cx231xx|USB Live)[^\n]*\n((?:[ \t]+/dev/\S+\n?)+)", out, re.I)
        video = next(iter(re.findall(r"/dev/video\d+", m.group(1))), None) if m else None
    if not audio:
        a = re.search(r"card (\d+): (Cx231xx\w*)", run(["arecord", "-l"]).stdout)
        audio = f"hw:CARD={a.group(2)},DEV=0" if a else None
    return video, audio


def setup(video):
    run(["v4l2-ctl", "-d", video, "-i", INPUT, "-s", STANDARD])
    run(["v4l2-ctl", "-d", video, f"--set-fmt-video=width=720,height={HEIGHT},pixelformat=YUYV"])


def capture_cmd(out):
    """ffmpeg command: master file plus the monitor stream on stdout."""
    size = f"720x{HEIGHT}"
    if FAKE:  # 6 s blue, 12 s test picture, then blue
        graph = (f"color=c=0x2020e8:s={size}:r={RATE}:d=6[a];testsrc2=s={size}:r={RATE}:d=12[b];"
                 f"color=c=0x2020e8:s={size}:r={RATE}:d=3600[c];[a][b][c]concat=n=3:v=1:a=0[out0]")
        ins = ["-re", "-f", "lavfi", "-i", graph,
               "-re", "-f", "lavfi", "-i", "sine=f=440:r=48000,aformat=channel_layouts=stereo"]
        ts = []
    else:
        video, audio = find_devices()
        if not video or not audio:
            sys.exit(f"grabber not found (video={video}, audio={audio}). Is it plugged in?")
        setup(video)
        # Both inputs get wall-clock timestamps (-ts mono2abs, ALSA does it by itself) and
        # -copyts keeps them, so picture and sound stay aligned by capture time instead of
        # each being shifted to zero on its own.
        ins = ["-f", "v4l2", "-thread_queue_size", "4096", "-ts", "mono2abs", "-standard", STANDARD.upper(),
               "-input_format", "yuyv422", "-video_size", size, "-framerate", RATE, "-i", video,
               "-itsoffset", AUDIO_OFFSET, "-f", "alsa", "-thread_queue_size", "4096",
               "-sample_rate", "48000", "-channels", "2", "-i", audio]
        ts = ["-copyts", "-output_ts_offset", f"-{time.time():.3f}"]
    if LOSSLESS:  # exact copy of what the grabber sends, about 26 GB per hour
        enc = ["-vf", f"setfield={FIELD}", "-c:v", "ffv1", "-level", "3", "-g", "1", "-slices", "12",
               "-slicecrc", "1", "-threads", "4", "-pix_fmt", "yuv422p", "-c:a", "pcm_s16le"]
    else:  # good quality, about 4 GB per hour
        # Interlaced H.264 keeps both fields as on the tape. scale=interl=1 builds the 4:2:0
        # colour per field, so moving edges get no colour smear. A keyframe every second keeps
        # the blue-trim cut close; maxrate caps the snow between recordings. FLAC is lossless.
        # Preset faster: on worst-case snow a small Intel NUC encodes medium at only 1.29x real
        # time, fast 1.48x, faster 2.62x. A live capture needs the margin.
        enc = ["-vf", f"setfield={FIELD},scale=interl=1,format=yuv420p", "-c:v", "libx264",
               "-preset", "faster", "-crf", "18", "-maxrate", "12M", "-bufsize", "24M",
               "-g", str(round(FPS)), "-flags", "+ildct+ilme", "-x264-params", f"{FIELD}=1",
               "-threads", "6", "-c:a", "flac"]
    # -aspect 4:3: the grabber reports no pixel shape, so players would show the picture too narrow.
    master = ["-map", "0:v", "-map", "1:a", *enc, "-aspect", "4:3", "-fps_mode", "passthrough",
              *ts, str(out)]
    monitor = ["-map", "0:v", "-vf", f"fps={MFPS},scale={MW}:{MH}", "-pix_fmt", "rgb24",
               "-f", "rawvideo", "pipe:1"]
    return ["ffmpeg", "-hide_banner", "-nostats", "-loglevel", "warning", "-y", *ins, *master, *monitor]


def is_blue(frame):
    """True when the frame is the camcorder's blue 'no tape' screen."""
    n = blue = 0
    for i in range(0, FRAME, 3):
        r, g, b = frame[i], frame[i + 1], frame[i + 2]
        n += 1
        if b > 150 and r < 100 and g < 100 and b - max(r, g) > 80:
            blue += 1
    return blue / n > 0.9


class Monitor:
    """Reads monitor frames from ffmpeg's stdout without blocking forever."""

    def __init__(self, proc):
        self.fd = proc.stdout.fileno()
        self.buf = bytearray()

    def frame(self, timeout=10.0):
        """One frame, b"" at end of stream, or None when nothing arrived in time."""
        deadline = time.time() + timeout
        while len(self.buf) < FRAME:
            left = deadline - time.time()
            if left <= 0 or not select.select([self.fd], [], [], left)[0]:
                return None
            chunk = os.read(self.fd, 65536)
            if not chunk:
                return b""
            self.buf += chunk
        out = bytes(self.buf[:FRAME])
        del self.buf[:FRAME]
        return out


# ---------- checking a file ----------
def video_info(path):
    info = run([*LOW, "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                "stream=width,height,field_order,pix_fmt,codec_name", "-of", "json", str(path)]).stdout
    return (json.loads(info or "{}").get("streams") or [{}])[0]


def qc(path):
    """Measure a capture. Returns a dict and a one-line verdict."""
    path = str(path)
    st = video_info(path)
    ft = 1001 / 30000 if st.get("height") == 480 else 0.04  # one frame in seconds (NTSC or PAL)
    v = run([*LOW, "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "packet=pts_time",
             "-of", "csv=p=0", path]).stdout.split()
    pts = sorted(float(x) for x in v if x and x != "N/A")
    frames = len(pts)
    gaps = missing = 0
    worst = 0.0
    end = pts[-1] if pts else 0
    for a, b in zip(pts, pts[1:]):
        if b > end - 0.5:  # the stream-copy cut drops a few H.264 B-frames at the very end (blue tail)
            continue
        d = b - a
        worst = max(worst, d)
        if d > 1.5 * ft:
            gaps += 1
            missing += round(d / ft) - 1
    span = (pts[-1] - pts[0] + ft) if pts else 0
    a = run([*LOW, "ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries",
             "packet=pts_time,duration_time", "-of", "csv=p=0", path]).stdout.split()
    first_a = last_a = None
    for row in a:
        p = row.split(",")
        if p[0] and p[0] != "N/A":
            t = float(p[0])
            first_a = t if first_a is None else first_a
            last_a = t + (float(p[1]) if len(p) > 1 and p[1] not in ("", "N/A") else 0)
    alen = (last_a - first_a) if first_a is not None else 0
    lv = run([*LOW, "ffmpeg", "-hide_banner", "-i", path, "-map", "0:a", "-af",
              "astats=measure_overall=none:measure_perchannel=Peak_level+RMS_level", "-f", "null", "-"]).stderr
    peaks = [float(x) for x in re.findall(r"Peak level dB: (-?[\d.]+|-inf)", lv) if x != "-inf"]
    size = os.path.getsize(path)
    res = {"file": os.path.basename(path), "frames": frames, "seconds": round(span, 2),
           "timestamp_gaps": gaps, "frames_missing": missing, "longest_step_ms": round(worst * 1000),
           "sound_seconds": round(alen, 2), "sound_minus_picture_s": round(alen - span, 2),
           "peak_db_per_channel": peaks, "video": st, "gb": round(size / 1e9, 2),
           "mbit_s": round(size * 8 / 1e6 / span, 1) if span else 0}
    bad = []
    if missing:
        bad.append(f"{missing} frames missing in {gaps} places")
    if abs(alen - span) > 0.5:
        bad.append(f"sound is {alen - span:+.1f} s vs picture")
    if not peaks or max(peaks) < -50:
        bad.append("no sound")
    verdict = "OK" if not bad else "CHECK: " + "; ".join(bad)
    return res, f"{hms(span)}  {frames} frames  {res['gb']} GB  {verdict}"


# ---------- recording ----------
def write_state(**kw):
    BASE.mkdir(parents=True, exist_ok=True)
    tmp = STATE.with_suffix(".tmp")
    tmp.write_text(json.dumps({"updated": time.strftime("%H:%M:%S"), **kw}))
    tmp.replace(STATE)


def stop_ffmpeg(p):
    try:
        p.stdin.write(b"q")
        p.stdin.flush()
    except OSError:
        pass
    try:
        p.wait(timeout=60)
    except subprocess.TimeoutExpired:
        p.send_signal(signal.SIGINT)
        try:
            p.wait(timeout=30)
        except subprocess.TimeoutExpired:
            p.kill()


def one_take(once_started=None):
    """Record until one tape is finished. Returns the final file, or None when only blue was seen."""
    for d in (RAW, DONE):
        d.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y-%m-%d_%H-%M-%S")
    raw = RAW / f"raw_{stamp}.mkv"
    errlog = open(RAW / f"raw_{stamp}.log", "w")
    p = subprocess.Popen(capture_cmd(raw), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=errlog)
    mon = Monitor(p)
    first = last = None  # media seconds of the first and last picture
    i = quiet = 0
    reason = "ffmpeg ended"
    while True:
        frame = mon.frame()
        if frame is None:  # nothing for 10 s
            quiet += 1
            if STOPFLAG.exists():
                reason = "stop requested"
                break
            if quiet >= 3:
                reason = "grabber sent nothing for 30 s"
                break
            continue
        if not frame:
            break
        quiet = 0
        t = i / MFPS
        i += 1
        if not is_blue(frame):
            if first is None:
                first = t
                say("Picture: a tape is playing, keeping this recording.")
            last = t
        if i % (MFPS * 5) == 0:
            free = free_gb()
            write_state(state="recording" if first is not None else "waiting for a tape", raw=raw.name,
                        seconds=t, picture_from=first, picture_to=last,
                        raw_gb=round(raw.stat().st_size / 1e9, 2) if raw.exists() else 0,
                        free_gb=round(free, 1))
            if free < MIN_FREE_GB:
                reason = "disk almost full"
                break
        if STOPFLAG.exists():
            reason = "stop requested"
            break
        if first is not None and t - last >= STOP_AFTER:
            reason = f"no picture for {STOP_AFTER:.0f} s"
            break
        if first is None and t >= STANDBY_MAX:
            reason = "standby recycle"
            break
    stop_ffmpeg(p)
    errlog.close()
    if first is None:
        raw.unlink(missing_ok=True)  # only blue screen, nothing recorded
        if reason == "standby recycle":
            (RAW / f"raw_{stamp}.log").unlink(missing_ok=True)
        return None, reason
    say(f"Tape ended ({reason}). Saving it in the background; already recording again.")
    return (raw, stamp, first, last, i / MFPS, reason), reason


def finish(raw, stamp, first, last, total, reason):
    """Cut the blue head and tail off one recording, check it, log it. Runs in a background
    thread so the next recording starts at once (a full tape takes minutes to cut and check)."""
    start = max(0.0, first - PRE)
    final = DONE / f"tape_{stamp}.mkv"
    total = max(total, 1.0)
    # room for the cut copy, and still MIN_FREE_GB + 5 left so the running recording never fills the disk
    need = raw.stat().st_size / 1e9 * min(1.0, (last - start + POST) / total) + MIN_FREE_GB + 5
    if free_gb() < need:  # no room for a cut copy: keep the whole recording, blue parts included
        final = DONE / f"tape_{stamp}_uncut.mkv"
        raw.replace(final)
        res, line = qc(final)
        (final.with_suffix(".json")).write_text(json.dumps(res, indent=1))
        say(f"Not enough room to cut, kept it whole: {final.name}: {line}")
        log(f"{final.name}  {line}  (uncut, {reason})")
        return final
    cut = run([*LOW, "ffmpeg", "-v", "error", "-y", "-ss", f"{start:.3f}", "-i", str(raw), "-t",
               f"{last - start + POST:.3f}", "-map", "0", "-c", "copy", str(final)])
    if cut.returncode != 0 or not final.exists():
        say(f"PROBLEM: cutting failed, the full recording stays in {raw}: {cut.stderr[-300:]}")
        log(f"{raw.name}  PROBLEM cutting failed, raw kept")
        return raw
    res, line = qc(final)
    expect = (last - start + POST) * FPS
    if abs(res["frames"] - expect) <= 50:  # the cut copy holds every picture frame: drop the blue-padded raw
        raw.unlink()
    else:
        say(f"Kept the uncut file too ({raw.name}): frame count {res['frames']} vs expected {expect:.0f}.")
    (final.with_suffix(".json")).write_text(json.dumps(res, indent=1))
    say(f"Saved {final.name}: {line}")
    log(f"{final.name}  {line}")
    return final


def cmd_run(args):
    """Exits 0 only when stopped on purpose (stop, disk full, --once): run it as
    `until python3 tapecap.py run; do sleep 5; done` so a crash restarts it."""
    STOPFLAG.unlink(missing_ok=True)
    say(f"Ready. Press play on the camera. A tape counts as ended after {STOP_AFTER:.0f} s of blue screen.")
    savers = []
    last_problem = None
    while True:
        job = None
        try:
            if free_gb() < MIN_FREE_GB + 5:
                reason = "disk almost full"
            else:
                job, reason = one_take()
        except SystemExit as e:  # grabber not found: it may come back (USB hiccup)
            reason = f"grabber not found ({e})"
        except Exception as e:  # never let one odd error end the recording
            reason = f"error: {e!r}"
        if job:
            t = threading.Thread(target=finish, args=job)
            t.start()
            savers.append(t)
        if reason == "disk almost full":
            msg = (f"STOPPED: disk almost full ({free_gb():.0f} GB free). Move the finished tapes in "
                   f"{DONE} to another disk, then start the recorder again.")
            say(msg)
            log(msg)
            break
        if reason == "stop requested" or (args.once and job):
            break
        if reason == "standby recycle" or reason.startswith("no picture"):
            last_problem = None
            continue
        if reason != last_problem:  # log a problem once, not every retry
            say(f"Problem: {reason}. Trying again every 3 s.")
            log(f"PROBLEM {reason}")
            last_problem = reason
        for _ in range(3):
            if STOPFLAG.exists():
                break
            time.sleep(1)
        if STOPFLAG.exists():
            break
    if savers and any(t.is_alive() for t in savers):
        say("Waiting for the last tape to be saved.")
    for t in savers:
        t.join()
    STOPFLAG.unlink(missing_ok=True)
    write_state(state="stopped")
    say("Stopped.")


def cmd_test(args):
    TESTS.mkdir(parents=True, exist_ok=True)
    out = TESTS / f"test_{time.strftime('%H-%M-%S')}.mkv"
    errlog = open(out.with_suffix(".log"), "w")
    p = subprocess.Popen(capture_cmd(out), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=errlog)
    mon = Monitor(p)
    blue = n = 0
    while n < args.seconds * MFPS:
        frame = mon.frame()
        if not frame:
            print("no frames from the grabber" if frame is None else "ffmpeg ended early")
            break
        n += 1
        blue += is_blue(frame)
    stop_ffmpeg(p)
    errlog.close()
    err = out.with_suffix(".log").read_text().strip()
    if err:
        print("ffmpeg messages:")
        print(err[-1500:])
    res, line = qc(out)
    print(json.dumps(res, indent=1))
    print(f"monitor: {n} looks, {blue} blue, {n - blue} picture")
    print(f"{out}: {line}")


def cmd_view(args):
    """Make a copy for watching: smooth 50 (NTSC: 60) frames per second, 4:3, sound on both
    speakers, MP4."""
    src = Path(args.file)
    out = Path(args.out) if args.out else src.with_name(src.stem + "_view.mp4")
    st = video_info(src)
    height = st.get("height") or HEIGHT
    width = 640 if height == 480 else 768  # square pixels for 4:3
    # ffprobe calls top-field-first H.264 "tb" and FFV1 "tt": the first letter is the field shown first
    parity = {"t": "tff", "b": "bff"}.get(str(st.get("field_order", ""))[:1], FIELD)
    lv = run(["ffmpeg", "-hide_banner", "-i", str(src), "-map", "0:a", "-af",
              "astats=measure_overall=none:measure_perchannel=RMS_level", "-f", "null", "-"]).stderr
    rms = [float(x) if x != "-inf" else -200.0 for x in re.findall(r"RMS level dB: (-?[\d.]+|-inf)", lv)]
    if len(rms) >= 2 and abs(rms[0] - rms[1]) > 6:  # mono tape sound sits on one side only
        loud = 0 if rms[0] > rms[1] else 1
        pan = f"pan=stereo|c0=c{loud}|c1=c{loud},"
    else:
        pan = ""
    cmd = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", str(src),
           "-vf", f"bwdif=mode=send_field:parity={parity}:deint=all,scale={width}:{height}:flags=lanczos,setsar=1",
           "-c:v", "libx264", "-preset", "slow", "-crf", "18", "-pix_fmt", "yuv420p",
           "-af", pan + "loudnorm=I=-16:TP=-1.5:LRA=11,aresample=48000", "-c:a", "aac", "-b:a", "192k",
           "-movflags", "+faststart", str(out)]
    r = run(cmd)
    if r.returncode != 0:
        sys.exit("viewing copy failed: " + r.stderr[-500:])
    info = run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                "stream=width,height,r_frame_rate,nb_frames:format=duration,size", "-of", "json", str(out)]).stdout
    print(f"sound: channel levels {rms}, {'copied the louder side to both speakers' if pan else 'kept as is'}")
    print(info)
    print(f"viewing copy: {out}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--version", action="version", version=f"tapecap {__version__}")
    sub =ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run")
    r.add_argument("--once", action="store_true", help="quit after the first finished tape")
    t = sub.add_parser("test")
    t.add_argument("seconds", type=int)
    q = sub.add_parser("qc")
    q.add_argument("file")
    v = sub.add_parser("view")
    v.add_argument("file")
    v.add_argument("out", nargs="?")
    for name in ("probe", "status", "stop"):
        sub.add_parser(name)
    args = ap.parse_args()
    if args.cmd == "run":
        cmd_run(args)
    elif args.cmd == "test":
        cmd_test(args)
    elif args.cmd == "qc":
        res, line = qc(args.file)
        print(json.dumps(res, indent=1))
        print(line)
    elif args.cmd == "view":
        cmd_view(args)
    elif args.cmd == "probe":
        video, audio = find_devices()
        print(f"video: {video}\naudio: {audio}")
        if video:
            setup(video)
            print(run(["v4l2-ctl", "-d", video, "--get-input", "--get-standard", "--get-fmt-video"]).stdout)
    elif args.cmd == "status":
        print(STATE.read_text() if STATE.exists() else "not running")
        if LOG.exists():
            print("--- last tapes\n" + "".join(LOG.read_text().splitlines(True)[-5:]))
    elif args.cmd == "stop":
        BASE.mkdir(parents=True, exist_ok=True)
        STOPFLAG.touch()
        print("stop requested: the current recording is closed and checked first")


if __name__ == "__main__":
    main()
