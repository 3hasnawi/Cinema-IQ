#!/usr/bin/env bash
set -euo pipefail
out="${1:?output directory required}"
mkdir -p "$out"
pkg=com.cinemaplus.rebuilt
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb shell settings put global animator_duration_scale 1
adb shell run-as "$pkg" mkdir -p shared_prefs
printf '%s' '<map><boolean name="demo" value="true"/></map>' | adb shell "run-as $pkg sh -c 'cat >shared_prefs/cinema_library.xml'"
adb shell getprop ro.build.fingerprint > "$out/emulator.txt"
for mode in startup reduced-motion; do
  adb shell am force-stop "$pkg"
  if [[ "$mode" == reduced-motion ]]; then adb shell settings put global animator_duration_scale 0; fi
  adb shell screenrecord --size 960x540 --bit-rate 3500000 --time-limit 16 "/sdcard/$mode.mp4" &
  recording=$!
  sleep 1
  adb shell am start -W -n "$pkg/.MainActivity" > "$out/$mode-launch.txt"
  wait "$recording"
  adb pull "/sdcard/$mode.mp4" "$out/$mode.mp4"
  adb exec-out screencap -p > "$out/$mode.png"
  adb shell uiautomator dump /sdcard/tree.xml && adb pull /sdcard/tree.xml "$out/$mode.xml"
  adb shell pidof "$pkg"
done
adb shell input keyevent KEYCODE_DPAD_RIGHT
sleep 1
adb exec-out screencap -p > "$out/remote.png"
adb logcat -b crash -d > "$out/crash.txt"
