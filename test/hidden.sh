#!/bin/sh
# Runs a command on a virtual X display that is drawn in software: never on the desktop, the GPU or the speakers.
set -eu
runtime=$(mktemp -d)
trap 'rm -r "$runtime"' EXIT
unset WAYLAND_DISPLAY WAYLAND_SOCKET DBUS_SESSION_BUS_ADDRESS
export XDG_RUNTIME_DIR="$runtime" PLAYER_SILENT=1
export VK_ICD_FILENAMES="${LAVAPIPE:-$(ls /usr/share/vulkan/icd.d/lvp_icd*.json | head -n 1)}"
export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe
xvfb-run -a -s "-screen 0 1000x900x24" "$@"
