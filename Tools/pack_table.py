#!/usr/bin/env python3
from __future__ import annotations

from pathlib import Path
import struct
from typing import Iterable


def pack(entries: Iterable[tuple[str, str]], out_path: Path, magic: bytes) -> None:
    if len(magic) != 4:
        raise ValueError("magic must be exactly 4 bytes")

    sorted_entries = sorted(entries, key=lambda item: item[0].encode("utf-8"))
    for index in range(1, len(sorted_entries)):
        if sorted_entries[index][0] == sorted_entries[index - 1][0]:
            raise ValueError(f"duplicate key: {sorted_entries[index][0]!r}")

    header_size = 16
    index_entry_size = 12
    string_table_offset = header_size + len(sorted_entries) * index_entry_size

    index = bytearray()
    strings = bytearray()

    for key, value in sorted_entries:
        key_bytes = key.encode("utf-8")
        value_bytes = value.encode("utf-8")
        if len(key_bytes) > 0xFFFF:
            raise ValueError(f"key too long: {key!r}")
        if len(value_bytes) > 0xFFFF:
            raise ValueError(f"value too long for key: {key!r}")

        key_offset = string_table_offset + len(strings)
        strings.extend(key_bytes)
        value_offset = string_table_offset + len(strings)
        strings.extend(value_bytes)

        index.extend(struct.pack(">IHIH", key_offset, len(key_bytes), value_offset, len(value_bytes)))

    header = bytearray()
    header.extend(magic)
    header.extend(struct.pack(">HIIH", 1, len(sorted_entries), string_table_offset, 0))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(bytes(header + index + strings))
