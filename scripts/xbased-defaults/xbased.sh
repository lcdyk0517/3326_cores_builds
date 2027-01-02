#!/bin/bash
# EmulationStation launcher for xbased (original Xbox): xbased.sh <rom>
# Everything it writes is in xbox/xbased on the card the game is on (/roms or
# /roms2): xbased.ini, settings/ (per game), hdd/ (the Xbox's hard disk with the
# saves), shader caches, the log.
rom="${1:-}"

# xbased needs Vulkan, which the 4.4 kernel does not provide. Show a notice
# and wait for A/B instead of dropping the user back with a black screen.
case "$(uname -r)" in
  4.4*)
    export TERM=linux
    sudo chmod 666 /dev/tty1 2>/dev/null
    printf "\033c" > /dev/tty1
    dialog --title "Xbox" --infobox $'Vulkan is not available on the 4.4 kernel.\n\nSwitch to the 5.10 kernel and start the game again.\n\nPress A or B to exit.' 12 64 > /dev/tty1 2>&1
    . /usr/local/bin/buttonmon.sh 2>/dev/null
    dev="/dev/input/event${event_num:-2}"
    btn_a="${event_btn_a:-BTN_EAST}"
    btn_b="${event_btn_b:-BTN_SOUTH}"
    while :; do
      evtest --query "$dev" EV_KEY "$btn_a" >/dev/null 2>&1
      [ $? -eq 10 ] && break
      evtest --query "$dev" EV_KEY "$btn_b" >/dev/null 2>&1
      [ $? -eq 10 ] && break
      sleep 0.1
    done
    printf "\033c" > /dev/tty1
    exit 0
    ;;
esac

app=/opt/xbased
root=/roms/xbox
case "${rom}" in /roms2/*) root=/roms2/xbox ;; esac
data="${root}/xbased"
[ -x "${app}/xbased" ] || { echo "Xbox: missing ${app}/xbased"; sleep 5; exit 1; }

mkdir -p "${data}/settings"
[ -f "${data}/xbased.ini" ] || cp "${app}/xbased.ini" "${data}/xbased.ini"

# Ensure zram swap is up before the emulator (the 3326 has 1 GB RAM).
# ArkOS normally sets it up at boot from /etc/zram.conf; krkr2's launcher
# re-checks it, and so do we, falling back to a 512M lz4 zram.
ensure_zram() {
  grep -q -E "zram0|swapfile" /proc/swaps 2>/dev/null && return 0
  if [ -x /usr/local/bin/zram-setup.sh ]; then
    sudo /usr/local/bin/zram-setup.sh start >/dev/null 2>&1 || true
  fi
  if ! grep -q zram0 /proc/swaps 2>/dev/null && sudo modprobe zram 2>/dev/null; then
    echo lz4 | sudo tee /sys/block/zram0/comp_algorithm >/dev/null 2>&1 || true
    echo 512M | sudo tee /sys/block/zram0/disksize >/dev/null 2>&1 || true
    sudo mkswap /dev/zram0 >/dev/null 2>&1
    sudo swapon /dev/zram0 -p 100 2>/dev/null || true
  fi
}
ensure_zram

export XDG_DATA_HOME="${root}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/1000}"
export SDL_VIDEODRIVER=kmsdrm
export SDL_AUDIODRIVER=alsa
# The angle the panel is mounted at, clockwise
if [ -x /usr/local/bin/console_detect ]; then
  XBASED_PANEL_ROTATION="$(/usr/local/bin/console_detect -o 2>/dev/null)"
  export XBASED_PANEL_ROTATION
fi
# Start+Select closes the game, FN opens the menu
export XBASED_PAD_QUIT=1
# By position, as on an Xbox pad: A is below, B on the right
export SDL_GAMECONTROLLERCONFIG="190000004b4800000011000000010000,GO-Super Gamepad,x:b3,a:b0,b:b1,y:b2,back:b12,start:b13,dpleft:b10,dpdown:b9,dpright:b11,dpup:b8,leftshoulder:b4,lefttrigger:b6,rightshoulder:b5,righttrigger:b7,leftstick:b14,rightstick:b15,guide:b16,leftx:a0,lefty:a1,rightx:a2,righty:a3,platform:Linux,"

"${app}/xbased" ${rom:+"${rom}"} > "${data}/last_run.log" 2>&1
rc=$?

# Started by hand with ES stopped: bring the UI back instead of leaving tty1.
if ! systemctl is-active --quiet emulationstation; then
  sudo systemctl start emulationstation
fi
sync
exit $rc
