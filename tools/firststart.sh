#!/bin/bash
# Xcode 27 opens with a page about agents, and no setting skips it. Answer it (Never, Continue) over the screen itself.
# Env: ACCT_PW. The places are for 1024x768.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
python3 -m venv /tmp/venv > /dev/null && /tmp/venv/bin/pip -q install pycryptodome > /dev/null 2>&1
for i in $(seq 1 60); do pgrep -x Xcode > /dev/null && break; sleep 1; done
sleep 30
mkdir -p /tmp/first
RFB_USER="$USER" RFB_PASS="$ACCT_PW" \
  RFB_ACTIONS='click:512,560;sleep:1;click:364,430;sleep:1;click:364,430;sleep:1;shot:first-a;click:686,636;sleep:12;shot:first-b' \
  /tmp/venv/bin/python "$here/rfbprobe.py" 127.0.0.1 5900 /tmp/first/first.png ard > /tmp/first/first.log 2>&1
echo "first start rc=$?"
