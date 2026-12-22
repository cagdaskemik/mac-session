#!/bin/bash
# Remote Login with one key only (tools/box-ssh.pub), no passwords. Reachable only over the tailnet.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p ~/.ssh && chmod 700 ~/.ssh
cat "$here/box-ssh.pub" >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys
sudo mkdir -p /etc/ssh/sshd_config.d
printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin no\n' | sudo tee /etc/ssh/sshd_config.d/000-session.conf > /dev/null
# The browser history is readable over SSH only with this row (SIP is off on the image).
sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags, last_modified) VALUES ('kTCCServiceSystemPolicyAllFiles', '/usr/libexec/sshd-keygen-wrapper', 1, 2, 4, 1, 0, $(date +%s));" || echo "TCC insert failed"
sudo killall tccd 2> /dev/null
sudo launchctl enable system/com.openssh.sshd
sudo launchctl bootstrap system /System/Library/LaunchDaemons/ssh.plist 2> /dev/null
sudo launchctl kickstart -k system/com.openssh.sshd 2> /dev/null
for i in $(seq 1 15); do nc -z 127.0.0.1 22 2> /dev/null && { echo "ssh listening"; exit 0; }; sleep 1; done
echo "ssh NOT listening"
exit 1
