#!/bin/sh
# Runs the script for this system: shots.py on macOS, shots.ps1 on Windows (Git Bash).
here=$(cd "$(dirname "$0")" && pwd)
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    exec powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$here/shots.ps1")" "$@" ;;
  *)
    exec python3 "$here/shots.py" "$@" ;;
esac
