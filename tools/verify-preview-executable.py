"""Compare stripped Mach-O slices from the original and preview signatures."""

import hashlib
import struct
import sys
from pathlib import Path


def normalized(path):
    data = bytearray(path.read_bytes())
    magic, _, _, _, count, command_bytes, _, _ = struct.unpack_from("<8I", data)
    if magic != 0xFEEDFACF:
        raise ValueError(f"{path.name}: expected a little-endian 64-bit Mach-O")

    offset = 32
    end = offset + command_bytes
    found_linkedit = False
    for _ in range(count):
        command, size = struct.unpack_from("<2I", data, offset)
        if size < 8 or offset + size > end or end > len(data):
            raise ValueError(f"{path.name}: invalid Mach-O load command")
        if command == 0x19 and size >= 72 and data[offset + 8:offset + 24].rstrip(b"\0") == b"__LINKEDIT":
            if found_linkedit:
                raise ValueError(f"{path.name}: multiple __LINKEDIT segments")
            # codesign can leave a different reserved VM size after signature removal.
            struct.pack_into("<Q", data, offset + 32, 0)
            found_linkedit = True
        offset += size
    if not found_linkedit or offset != end:
        raise ValueError(f"{path.name}: could not verify the __LINKEDIT segment")
    return data


staging = Path(sys.argv[1])
digest = hashlib.sha256()
for architecture in ("arm64", "x86_64"):
    original = normalized(staging / f"original-{architecture}")
    preview = normalized(staging / f"preview-{architecture}")
    if original != preview:
        raise SystemExit(f"The {architecture} executable differs beyond code signing.")
    digest.update(hashlib.sha256(original).digest())
print(digest.hexdigest())
