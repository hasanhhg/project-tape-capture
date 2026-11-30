"""Tests for linux/tapecap.py.

The quick tests run anywhere. The end-to-end tests record the built-in fake tape
(TAPECAP_FAKE=1) with ffmpeg on Linux; each takes about 30 seconds.

    python3 -m pytest -v tests/
"""
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "linux" / "tapecap.py"
sys.path.insert(0, str(SCRIPT.parent))
import tapecap  # noqa: E402

PIXELS = tapecap.MW * tapecap.MH
BLUE = bytes([0x20, 0x20, 0xE8])  # the camera's "no tape" blue


# ---------- quick tests ----------
def test_blue_screen_means_no_tape():
    assert tapecap.is_blue(BLUE * PIXELS)


def test_normal_picture_is_recorded():
    assert not tapecap.is_blue(bytes([128, 110, 90]) * PIXELS)


def test_dark_scene_keeps_recording():
    assert not tapecap.is_blue(bytes(tapecap.FRAME))


def test_blue_sky_over_a_landscape_keeps_recording():
    sky = int(PIXELS * 0.8)
    assert not tapecap.is_blue(BLUE * sky + bytes([90, 120, 60]) * (PIXELS - sky))


def test_hms():
    assert tapecap.hms(0) == "0:00:00"
    assert tapecap.hms(3723.4) == "1:02:03"


def test_version():
    out = subprocess.run([sys.executable, str(SCRIPT), "--version"], capture_output=True, text=True)
    assert out.stdout.strip() == f"tapecap {tapecap.__version__}"


# ---------- end-to-end with the fake tape ----------
end_to_end = pytest.mark.skipif(
    not shutil.which("ffmpeg") or sys.platform == "win32",
    reason="needs Linux with ffmpeg",
)


def record_fake_tape(folder, standard):
    """The fake tape is 6 s blue, 12 s test picture, then blue."""
    env = dict(os.environ, TAPECAP_FAKE="1", TAPECAP_STOP_AFTER="5", TAPECAP_DIR=str(folder),
               TAPECAP_STANDARD=standard, TAPECAP_MIN_FREE_GB="0")
    r = subprocess.run([sys.executable, str(SCRIPT), "run", "--once"], env=env,
                       capture_output=True, text=True, timeout=240)
    assert r.returncode == 0, r.stdout + r.stderr
    tapes = sorted((folder / "done").glob("tape_*.mkv"))
    assert len(tapes) == 1, r.stdout
    return tapes[0], json.loads(tapes[0].with_suffix(".json").read_text())


@pytest.fixture(scope="module")
def pal_tape(tmp_path_factory):
    folder = tmp_path_factory.mktemp("pal")
    tape, report = record_fake_tape(folder, "pal")
    return folder, tape, report


@end_to_end
def test_pal_tape_is_trimmed_and_checked(pal_tape):
    folder, tape, report = pal_tape
    # kept: 2 s before the picture, 12 s of picture, 2 s after (plus up to 1 s to the keyframe)
    assert 15 <= report["seconds"] <= 18.5, report
    assert report["frames_missing"] == 0, report
    assert abs(report["sound_minus_picture_s"]) < 0.5, report
    assert report["video"]["height"] == 576
    assert report["video"]["field_order"] in ("tt", "tb")  # top field first
    assert "OK" in (folder / "log.txt").read_text()
    assert not list((folder / "raw").glob("*.mkv")), "the uncut recording should be removed"


@end_to_end
def test_ntsc_tape_is_trimmed_and_checked(tmp_path):
    tape, report = record_fake_tape(tmp_path, "ntsc")
    assert 15 <= report["seconds"] <= 18.5, report
    assert report["frames_missing"] == 0, report
    assert report["video"]["height"] == 480
    assert report["video"]["field_order"] in ("bb", "bt")  # bottom field first


@end_to_end
def test_viewing_copy_is_smooth_and_4_by_3(pal_tape):
    folder, tape, report = pal_tape
    out = folder / "view.mp4"
    r = subprocess.run([sys.executable, str(SCRIPT), "view", str(tape), str(out)],
                       capture_output=True, text=True, timeout=600)
    assert r.returncode == 0, r.stdout + r.stderr
    info = json.loads(subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
         "stream=width,height,r_frame_rate", "-of", "json", str(out)],
        capture_output=True, text=True).stdout)["streams"][0]
    assert (info["width"], info["height"], info["r_frame_rate"]) == (768, 576, "50/1")
