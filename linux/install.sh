#!/bin/sh
# Installs what tapecap needs on Ubuntu or Debian, then checks the grabber's driver and firmware.
# Run it once: ./install.sh   (it asks for your password for the installs)
set -e

echo "== Installing ffmpeg, v4l-utils, alsa-utils and python3"
sudo apt-get update
sudo apt-get install -y ffmpeg v4l-utils alsa-utils python3

echo "== Giving $USER access to video and sound devices"
sudo usermod -aG video,audio "$USER"

echo "== Checking the cx231xx driver"
if ! modinfo cx231xx >/dev/null 2>&1; then
    echo "   The cx231xx driver is missing. Try: sudo apt-get install linux-modules-extra-$(uname -r)"
    echo "   Then run this script again."
elif modinfo cx231xx | grep -qi 'v1D19p6108'; then
    echo "   OK: this kernel ($(uname -r)) knows the Envivo grabber (USB id 1d19:6108)."
else
    echo "   The driver is there, but this kernel ($(uname -r)) does not list USB id 1d19:6108."
    echo "   Other cx231xx grabbers may still work. For the Envivo, update the system"
    echo "   (sudo apt-get update && sudo apt-get full-upgrade), reboot, and run this script again."
fi

echo "== Checking the grabber's firmware"
if ls /lib/firmware/v4l-cx231xx-avcore-01.fw* >/dev/null 2>&1; then
    echo "   OK: firmware v4l-cx231xx-avcore-01.fw is present."
else
    echo "   Firmware missing. Installing linux-firmware (a large download)."
    sudo apt-get install -y linux-firmware
fi

chmod +x "$(dirname "$0")/start-recorder.sh"
echo
echo "Done. Log out and back in (or reboot) once, so the video and audio access takes effect."
echo "Then plug in the grabber and run:  python3 tapecap.py probe"
