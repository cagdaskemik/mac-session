#!/bin/bash
# Turn on Screen Sharing for the logged-in runner session. Env: ACCT_PW (account password, also the
# source of the 8-char VNC password). Prints no secret. macos-26 only (macos-15 frames stay black).
set -uo pipefail
: "${ACCT_PW:?}"
VNC_PW="${ACCT_PW:0:8}"
here="$(cd "$(dirname "$0")" && pwd)"

# The runner account holds a Secure Token, so dscl/sysadminctl refuse a reset without the unknown old
# password. SIP is off on the image: write a fresh PBKDF2 shadow hash straight into the record.
sudo env ACCT_PW="$ACCT_PW" U="$USER" /usr/bin/python3 "$here/setshadow.py"
sudo killall opendirectoryd; sleep 2
if dscl . -authonly "$USER" "$ACCT_PW" > /dev/null 2>&1; then echo "account password set"; else echo "account password NOT set"; exit 1; fi

KS=/System/Library/CoreServices/RemoteManagement/ARDAgent.app/Contents/Resources/kickstart
sudo "$KS" -activate -configure -access -on -users "$USER" -privs -all -restart -agent -menu > /tmp/ks.log 2>&1
sudo "$KS" -configure -allowAccessFor -specifiedUsers >> /tmp/ks.log 2>&1
sudo "$KS" -configure -clientopts -setvnclegacy -vnclegacy yes -setvncpw -vncpw "$VNC_PW" >> /tmp/ks.log 2>&1
grep -c Done /tmp/ks.log | sed 's/^/kickstart steps done: /'

# Without these TCC rows the sharing agents send black frames.
SYS="/Library/Application Support/com.apple.TCC/TCC.db"
USR="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
IDS=""
for b in /System/Library/CoreServices/RemoteManagement/*.app /System/Library/CoreServices/RemoteManagement/*.bundle; do
  id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$b/Contents/Info.plist" 2>/dev/null) && IDS="$IDS $id"
done
NOW=$(date +%s)
for db in "$SYS" "$USR"; do
  for svc in kTCCServiceScreenCapture kTCCServicePostEvent kTCCServiceAccessibility kTCCServiceListenEvent; do
    for id in $IDS; do
      sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags, last_modified) VALUES ('$svc', '$id', 0, 2, 4, 1, 0, $NOW);" || echo "TCC insert failed $svc $id"
    done
  done
done
sudo killall tccd 2>/dev/null; killall tccd 2>/dev/null
sudo killall -9 screensharingd ScreensharingAgent ARDAgent 2>/dev/null
sleep 3

# No sleep, no screen saver, no lock while the operator works.
sudo pmset -a displaysleep 0 sleep 0 disksleep 0 > /dev/null
defaults -currentHost write com.apple.screensaver idleTime 0
for i in $(seq 1 30); do nc -z 127.0.0.1 5900 2> /dev/null && break; sleep 1; done
nc -z 127.0.0.1 5900 2> /dev/null && echo "screen sharing listening on 5900" || { echo "5900 not listening"; exit 1; }
