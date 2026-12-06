#!/usr/bin/env bash
# Builds Lock Guard, installs it to ~/Applications and launches it.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/bundle.sh

# The first version ran as a background agent; remove it so you don't get two notifications.
OLD_AGENT=com.alex-quiterio.lock-guard
launchctl bootout "gui/$(id -u)/$OLD_AGENT" >/dev/null 2>&1 || true
rm -f "$HOME/Library/LaunchAgents/$OLD_AGENT.plist"

pkill -x "Lock Guard" 2>/dev/null || true
while pgrep -x "Lock Guard" >/dev/null; do sleep 0.2; done
mkdir -p ~/Applications
rm -rf ~/Applications/"Lock Guard.app"
cp -R "build/Lock Guard.app" ~/Applications/
open ~/Applications/"Lock Guard.app"
echo "Installed ~/Applications/Lock Guard.app; look for the pirate flag in the menu bar"
