#!/bin/bash
# Pictures of the screen and the logs, encrypted for the box, into out/. ACTIONS drives the screen (rfbprobe.py).
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
E=/tmp/ev
mkdir -p "$E" out
# One page in Safari, so that its history can be read back below; then Safari is closed again.
open -a Safari "https://example.com/?session-check"
sleep 12
screencapture -x "$E/safari.png" > /dev/null 2>&1
bash "$here/links.sh" > "$E/links.txt" 2>&1
# The same over SSH, as the box will do it, with a key that lives a moment.
rm -f /tmp/t; ssh-keygen -q -t ed25519 -N '' -f /tmp/t; cat /tmp/t.pub >> ~/.ssh/authorized_keys
ssh -i /tmp/t -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o BatchMode=yes "$USER@127.0.0.1" "bash $here/links.sh" > "$E/links-ssh.txt" 2>&1
echo "links over ssh rc=$?, page found: $(grep -c session-check "$E/links-ssh.txt")"
sed -i '' '$d' ~/.ssh/authorized_keys; rm -f /tmp/t /tmp/t.pub
killall Safari 2> /dev/null; osascript -e 'tell application "System Events" to set frontmost of (first process whose name is "Xcode") to true' > /dev/null 2>&1; sleep 1
[ -x /tmp/venv/bin/python ] || { python3 -m venv /tmp/venv > /dev/null && /tmp/venv/bin/pip -q install pycryptodome > /dev/null 2>&1; }
RFB_USER="$USER" RFB_PASS="$ACCT_PW" RFB_ACTIONS="${ACTIONS:-}" /tmp/venv/bin/python "$here/rfbprobe.py" 127.0.0.1 5900 "$E/screen.png" ard > "$E/rfb.log" 2>&1
grep -E 'security|auth|init|non-black' "$E/rfb.log" | head -12
cp /tmp/prep.log /tmp/ks.log /tmp/xcode-defaults.txt "$E/" 2> /dev/null
defaults read com.apple.dt.Xcode > "$E/xcode-defaults-after.txt" 2>&1
cp /tmp/first/* "$E/" 2> /dev/null
defaults domains | tr "," "\n" | grep -i -E "xcode|dt\." > "$E/domains.txt" 2>&1
{ sw_vers; ls /Applications | grep -i xcode; ps axo comm | grep -i -E 'screenshar|ARDAgent|Xcode$'; } > "$E/machine.txt" 2>&1
COPYFILE_DISABLE=1 tar -C /tmp -czf /tmp/ev.tgz ev
O="$(brew --prefix openssl@3)/bin/openssl"; [ -x "$O" ] || O=openssl
"$O" rand -out /tmp/k 32
"$O" enc -aes-256-cbc -pbkdf2 -salt -in /tmp/ev.tgz -out out/ev.tgz.enc -pass file:/tmp/k
"$O" pkeyutl -encrypt -pubin -inkey "$here/artifact-pub.pem" -pkeyopt rsa_padding_mode:oaep -in /tmp/k -out out/k.enc
rm -rf /tmp/k /tmp/ev.tgz "$E"
ls out
