"""Root only. Replace a local user's ShadowHashData with SALTED-SHA512-PBKDF2 for ACCT_PW (env)."""
import hashlib, os, plistlib

user, pw = os.environ["U"], os.environ["ACCT_PW"].encode()
path = f"/var/db/dslocal/nodes/Default/users/{user}.plist"
with open(path, "rb") as f:
    rec = plistlib.load(f)
old = rec.get("ShadowHashData", [b""])[0]
try:
    print("old shadow keys:", sorted(plistlib.loads(old).keys()))
except Exception:
    print("old shadow unreadable")
print("authentication authority:", [a.split(";")[1] for a in rec.get("authentication_authority", []) if ";" in a])
salt, iterations = os.urandom(32), 45000
entropy = hashlib.pbkdf2_hmac("sha512", pw, salt, iterations, 128)
shadow = {"SALTED-SHA512-PBKDF2": {"entropy": entropy, "iterations": iterations, "salt": salt}}
rec["ShadowHashData"] = [plistlib.dumps(shadow, fmt=plistlib.FMT_BINARY)]
with open(path, "wb") as f:
    plistlib.dump(rec, f, fmt=plistlib.FMT_BINARY)
print("shadow hash written")
