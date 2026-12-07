#!/bin/bash
# Double-click to install Jarvis. Opens in Terminal and runs install.sh from this folder.
cd "$(dirname "$0")" || exit 1
chmod +x install.sh uninstall.sh orb/*.sh orb/discord/*.sh 2>/dev/null
clear
echo "J.A.R.V.I.S. installer"
echo "======================"
echo
read -r -p "Also set up the Discord bot (talk to Jarvis from your phone)? [y/N] " d
if [ "$d" = y ] || [ "$d" = Y ]; then ./install.sh --discord; else ./install.sh; fi
echo
read -r -p "Done. Press Return to close this window."
