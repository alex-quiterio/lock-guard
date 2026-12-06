#!/usr/bin/env bash
# Quits Lock Guard and removes the app and its login item. The log stays in ~/Library/Logs.
set -euo pipefail
pkill -x "Lock Guard" 2>/dev/null || true
launchctl bootout "gui/$(id -u)/com.alex-quiterio.lock-guard" >/dev/null 2>&1 || true
rm -f ~/Library/LaunchAgents/com.alex-quiterio.lock-guard.plist \
      ~/Library/LaunchAgents/com.alex-quiterio.lock-guard.login.plist
rm -rf ~/Applications/"Lock Guard.app"
echo "Uninstalled Lock Guard"
