#!/bin/sh
# Runs a command on a virtual X display that is drawn in software: never on the desktop, the GPU or the speakers.
# XVFB_ARGS has more arguments for the display. With `-extension Composite` its windows have no alpha: the software
# driver of Mesa before 24.0 draws nothing over X11 in one that has, as it sends its pictures with a depth of 24.
# Seen in the CI: 23.2.1 leaves the window empty, and draws with that argument; 25.2.8 and 26.2.4 draw without it.
set -eu
drivers=
for file in ${LAVAPIPE:-/usr/share/vulkan/icd.d/lvp_icd*.json}; do
  if [ ! -f "$file" ]; then
    echo "hidden.sh: no lavapipe driver at $file (Debian and Ubuntu: mesa-vulkan-drivers)" >&2
    exit 1
  fi
  drivers=$drivers${drivers:+:}$file
done

runtime=$(mktemp -d)
trap 'rm -r "$runtime"' EXIT
unset WAYLAND_DISPLAY WAYLAND_SOCKET
export XDG_RUNTIME_DIR="$runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/none" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$runtime/none" PLAYER_SILENT=1
export VK_DRIVER_FILES="$drivers" VK_ICD_FILENAMES="$drivers"
export __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json
# With no configuration ALSA finds no device, and the sound servers are looked for where there is none.
export ALSA_CONFIG_PATH=/dev/null PULSE_SERVER="unix:$runtime/none" JACK_NO_START_SERVER=1 JACK_DEFAULT_SERVER=none AUDIODEVICE=none
export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe
xvfb-run -a -s "-screen 0 1000x900x24 -noreset ${XVFB_ARGS:-}" "$@"
