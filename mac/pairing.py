"""The secret that the Mac and the iPad share.

Whoever has it can talk to Claude as the user, so every connection is encrypted and
checked with it. The iPad gets it once, from the QR code of `make pair`.
"""

import base64
import os
import pathlib
import secrets
import ssl
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent  # the project folder
KEY_FILE = ROOT / "pairing.local"  # not in git
CIPHER = "PSK-AES128-GCM-SHA256"  # the app offers the same one


def encode(key):
    return base64.urlsafe_b64encode(key).decode().rstrip("=")


def decode(text):
    text = text.strip()
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def new_key(replace=False):
    """Make a key file. Without replace, a key that another server just made wins."""
    fd, temporary = tempfile.mkstemp(dir=ROOT, prefix="pairing-", suffix=".local")  # mode 600
    with os.fdopen(fd, "w") as f:
        f.write(encode(secrets.token_bytes(32)) + "\n")
    if replace:
        os.replace(temporary, KEY_FILE)
        return
    try:
        os.link(temporary, KEY_FILE)
    except FileExistsError:
        pass
    finally:
        os.unlink(temporary)


def load_key():
    override = os.environ.get("CLAUDE_DRAW_KEY")  # used by the end-to-end test
    if override:
        return decode(override)
    if not KEY_FILE.exists():
        new_key()
    return decode(KEY_FILE.read_text())


def server_tls():
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.maximum_version = ssl.TLSVersion.TLSv1_2  # Apple's TLS has shared keys only in 1.2
    context.set_ciphers(CIPHER)
    # Read per connection, so that a new key works without a restart.
    context.set_psk_server_callback(lambda identity: load_key())
    return context
