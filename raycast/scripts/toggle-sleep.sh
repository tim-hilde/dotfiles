#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Toggle Sleep
# @raycast.mode silent

# Optional parameters:
# @raycast.icon ☕

# Documentation:
# @raycast.author Tim

# Needs /etc/sudoers.d/pmset:
# tim ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1

if [ "$(pmset -g | awk '/SleepDisabled/ {print $2}')" = "1" ]; then
  value=0
  message="💤 Ruhezustand wieder an"
else
  value=1
  message="☕ Ruhezustand aus: Mac bleibt wach"
fi

if ! sudo -n /usr/bin/pmset -a disablesleep "$value" 2>/dev/null; then
  echo "sudoers-Eintrag fehlt: /etc/sudoers.d/pmset"
  exit 1
fi

echo "$message"
