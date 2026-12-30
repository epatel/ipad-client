# /// script
# requires-python = ">=3.13"
# dependencies = ["segno>=1.6"]
# ///
"""Show the QR code that pairs an iPad with this Mac. --new first makes a new key."""

import sys

import segno

import pairing

if "--new" in sys.argv:
    pairing.new_key(replace=True)
    print("New key: iPads that were paired before must be paired again.")
url = f"claude-draw://pair?key={pairing.encode(pairing.load_key())}"
segno.make(url).terminal(compact=True)
print("Install the app on the iPad, then scan this with the iPad's Camera and tap the link.")
print("Keep it to yourself: whoever scans it can talk to Claude as you.")
