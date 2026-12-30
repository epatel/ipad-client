"""Advertise a port with the Bonjour service that is part of macOS.

macOS drops the advertisement when this process ends, however it ends.
"""

import ctypes
import socket

SERVICE = b"_claude-draw._tcp"  # also in ipad/Info.plist and Sessions.swift
MAX_NAME = 63  # bytes


def advertise(name, port):
    """Return a reference that must be kept. If the name is taken, macOS adds a number."""
    register = ctypes.CDLL("/usr/lib/libSystem.B.dylib").DNSServiceRegister
    register.argtypes = [
        ctypes.POINTER(ctypes.c_void_p), ctypes.c_uint32, ctypes.c_uint32,  # ref, flags, interface
        ctypes.c_char_p, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_char_p,  # name, type, domain, host
        ctypes.c_uint16, ctypes.c_uint16, ctypes.c_void_p,  # port, TXT record
        ctypes.c_void_p, ctypes.c_void_p,  # callback
    ]
    register.restype = ctypes.c_int32
    short = name.encode()[:MAX_NAME].decode(errors="ignore").encode()
    reference = ctypes.c_void_p()
    error = register(
        ctypes.byref(reference), 0, 0, short, SERVICE, None, None, socket.htons(port), 0, None, None, None
    )
    if error:
        raise OSError(f"Bonjour refused to advertise the server (error {error})")
    return reference
