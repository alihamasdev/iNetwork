#!/usr/bin/env python3
"""
Headless macOS `.DS_Store` & Alias Builder (`scripts/build-ds-store.py`)

Generates a valid 10,244-byte `Bud1` `.DS_Store` binary file directly in memory
(including Apple `bplist00` dictionaries, `vstl = icnv` Icon View enforcement, and
a Carbon `Alias` v2 record pointing to `.background/background.png`).

Works 100% headlessly — no Finder, no AppleScript, no third-party dependencies —
both locally and on GitHub Actions `macos-latest` runners.
"""

import argparse
import os
import struct
from typing import Any


def encode_sized_header(marker_high_nibble: int, length: int) -> bytes:
    if length < 15:
        return bytes([marker_high_nibble | length])
    if length < 256:
        return bytes([marker_high_nibble | 0x0F, 0x10, length])
    return struct.pack(">BBH", marker_high_nibble | 0x0F, 0x11, length)


def encode_bplist_scalar(kind: str, value: Any) -> bytes:
    if kind == "bool":
        return bytes([0x09 if value else 0x08])
    if kind == "int":
        if 0 <= value < 256:
            return bytes([0x10, value])
        return struct.pack(">BI", 0x12, value & 0xFFFFFFFF)
    if kind == "real":
        return struct.pack(">Bd", 0x23, float(value))
    if kind == "string":
        raw = value.encode("ascii")
        return encode_sized_header(0x50, len(raw)) + raw
    if kind == "data":
        return encode_sized_header(0x40, len(value)) + value
    raise ValueError(f"Unsupported bplist kind: {kind}")


def encode_binary_plist(entries: list[tuple[str, tuple[str, Any]]]) -> bytes:
    count = len(entries)
    num_objects = 1 + count * 2

    dict_header = encode_sized_header(0xD0, count)
    key_refs = bytes(1 + i for i in range(count))
    val_refs = bytes(1 + count + i for i in range(count))

    objects: list[bytes] = [dict_header + key_refs + val_refs]
    for key, _ in entries:
        objects.append(encode_bplist_scalar("string", key))
    for _, (kind, value) in entries:
        objects.append(encode_bplist_scalar(kind, value))

    magic = b"bplist00"
    offsets: list[int] = []
    cursor = len(magic)
    for obj in objects:
        offsets.append(cursor)
        cursor += len(obj)

    offset_table_offset = cursor
    offset_table = b"".join(struct.pack(">H", off) for off in offsets)

    trailer = bytearray(32)
    trailer[6] = 2  # offsetIntSize = 2 bytes
    trailer[7] = 1  # objectRefSize = 1 byte
    struct.pack_into(">Q", trailer, 8, num_objects)
    struct.pack_into(">Q", trailer, 16, 0)  # topObject = 0
    struct.pack_into(">Q", trailer, 24, offset_table_offset)

    return magic + b"".join(objects) + offset_table + bytes(trailer)


def encode_utf16be(text: str) -> bytes:
    return text.encode("utf-16-be")


def build_mac_alias_v2(volume_name: str, folder_name: str, file_name: str) -> bytes:
    vol_bytes = volume_name.encode("utf-8")[:27]
    file_bytes = file_name.encode("utf-8")[:63]

    header = bytearray(150)
    struct.pack_into(">H", header, 6, 2)  # Alias version 2
    struct.pack_into(">H", header, 8, 0)  # File alias (kind = 0)
    header[10] = len(vol_bytes)
    header[11 : 11 + len(vol_bytes)] = vol_bytes

    struct.pack_into(">I", header, 38, 0)  # volume creation date
    header[42:44] = b"H+"  # HFS+ signature
    struct.pack_into(">H", header, 44, 0)  # fixed disk
    struct.pack_into(">I", header, 46, 0xFFFFFFFF)  # parent CNID (resolve via path)
    header[50] = len(file_bytes)
    header[51 : 51 + len(file_bytes)] = file_bytes

    struct.pack_into(">I", header, 114, 0xFFFFFFFF)  # target CNID (resolve via path)
    struct.pack_into(">h", header, 130, -1)  # nlvlFrom
    struct.pack_into(">h", header, 132, -1)  # nlvlTo

    tag_chunks: list[bytes] = []

    def push_tag(tag: int, payload: bytes) -> None:
        tag_chunks.append(struct.pack(">hH", tag, len(payload)))
        tag_chunks.append(payload)
        if len(payload) % 2 == 1:
            tag_chunks.append(b"\x00")

    push_tag(0, folder_name.encode("utf-8"))

    file_utf16 = encode_utf16be(file_name)
    push_tag(14, struct.pack(">H", len(file_name)) + file_utf16)

    vol_utf16 = encode_utf16be(volume_name)
    push_tag(15, struct.pack(">H", len(volume_name)) + vol_utf16)

    push_tag(18, f"/{folder_name}/{file_name}".encode("utf-8"))
    push_tag(19, f"/Volumes/{volume_name}".encode("utf-8"))

    tag_chunks.append(struct.pack(">hH", -1, 0))

    record = bytearray(header + b"".join(tag_chunks))
    struct.pack_into(">H", record, 4, len(record))
    return bytes(record)


def encode_iloc_blob(x: int, y: int) -> bytes:
    buf = bytearray(b"\xff" * 16)
    struct.pack_into(">I", buf, 0, x)
    struct.pack_into(">I", buf, 4, y)
    struct.pack_into(">H", buf, 14, 0)
    return bytes(buf)


def encode_ds_store_record(file_name: str, code: str, rec_type: str, value: Any) -> bytes:
    name_utf16 = encode_utf16be(file_name)
    prefix = struct.pack(">I", len(file_name)) + name_utf16 + code.encode("ascii") + rec_type.encode("ascii")

    if rec_type == "long":
        return prefix + struct.pack(">I", int(value) & 0xFFFFFFFF)
    if rec_type == "type":
        raw = value.encode("ascii")
        assert len(raw) == 4
        return prefix + raw
    if rec_type == "blob":
        return prefix + struct.pack(">I", len(value)) + value
    raise ValueError(f"Unsupported record type: {rec_type}")


def build_dmg_ds_store(
    *,
    volume_name: str,
    background_folder: str,
    background_file: str,
    window_x: int,
    window_y: int,
    window_width: int,
    window_height: int,
    icon_size: int,
    text_size: int,
    items: list[tuple[str, int, int]],
) -> bytes:
    bwsp_plist = encode_binary_plist(
        [
            ("ContainerShowSidebar", ("bool", False)),
            ("ShowPathbar", ("bool", False)),
            ("ShowSidebar", ("bool", False)),
            ("ShowStatusBar", ("bool", False)),
            ("ShowTabView", ("bool", False)),
            ("ShowToolbar", ("bool", False)),
            (
                "WindowBounds",
                ("string", f"{{{{{window_x}, {window_y}}}, {{{window_width}, {window_height}}}}}"),
            ),
        ]
    )

    alias_record = build_mac_alias_v2(volume_name, background_folder, background_file)

    icvp_plist = encode_binary_plist(
        [
            ("arrangeBy", ("string", "none")),
            ("backgroundColorBlue", ("real", 1.0)),
            ("backgroundColorGreen", ("real", 1.0)),
            ("backgroundColorRed", ("real", 1.0)),
            ("backgroundImageAlias", ("data", alias_record)),
            ("backgroundType", ("int", 2)),
            ("gridOffsetX", ("real", 0.0)),
            ("gridOffsetY", ("real", 0.0)),
            ("gridSpacing", ("real", 100.0)),
            ("iconSize", ("real", float(icon_size))),
            ("labelOnBottom", ("bool", True)),
            ("scrollPositionX", ("real", 0.0)),
            ("scrollPositionY", ("real", 0.0)),
            ("showIconPreview", ("bool", True)),
            ("showItemInfo", ("bool", False)),
            ("textSize", ("real", float(text_size))),
            ("viewOptionsVersion", ("int", 1)),
        ]
    )

    records: list[tuple[str, str, str, Any]] = [
        (".", "bwsp", "blob", bwsp_plist),
        (".", "icvp", "blob", icvp_plist),
        (".", "vSrn", "long", 1),
        (".", "vstl", "type", "icnv"),
    ]
    for name, x, y in items:
        records.append((name, "Iloc", "blob", encode_iloc_blob(x, y)))

    records.sort(key=lambda r: (r[0].lower(), r[1]))

    encoded_records = b"".join(encode_ds_store_record(*r) for r in records)
    if 8 + len(encoded_records) > 4096:
        raise RuntimeError(f"DS_Store leaf node overflow ({8 + len(encoded_records)} > 4096)")

    file_buf = bytearray(10244)
    base = 4

    struct.pack_into(">I", file_buf, 0, 1)
    file_buf[base : base + 4] = b"Bud1"
    struct.pack_into(">I", file_buf, base + 4, 0x2000)
    struct.pack_into(">I", file_buf, base + 8, 0x0800)
    struct.pack_into(">I", file_buf, base + 12, 0x2000)
    struct.pack_into(">I", file_buf, base + 16, 0x100C)

    dsdb_offset = base + 0x0040
    struct.pack_into(">I", file_buf, dsdb_offset, 2)
    struct.pack_into(">I", file_buf, dsdb_offset + 4, 0)
    struct.pack_into(">I", file_buf, dsdb_offset + 8, len(records))
    struct.pack_into(">I", file_buf, dsdb_offset + 12, 1)
    struct.pack_into(">I", file_buf, dsdb_offset + 16, 4096)

    node_offset = base + 0x1000
    struct.pack_into(">I", file_buf, node_offset, 0)
    struct.pack_into(">I", file_buf, node_offset + 4, len(records))
    file_buf[node_offset + 8 : node_offset + 8 + len(encoded_records)] = encoded_records

    alloc_offset = base + 0x2000
    struct.pack_into(">I", file_buf, alloc_offset, 3)
    struct.pack_into(">I", file_buf, alloc_offset + 4, 0)
    struct.pack_into(">I", file_buf, alloc_offset + 8, 0x0000200B)
    struct.pack_into(">I", file_buf, alloc_offset + 12, 0x00000045)
    struct.pack_into(">I", file_buf, alloc_offset + 16, 0x0000100C)

    cursor = alloc_offset + 8 + 256 * 4
    struct.pack_into(">I", file_buf, cursor, 1)
    cursor += 4
    file_buf[cursor] = 4
    cursor += 1
    file_buf[cursor : cursor + 4] = b"DSDB"
    cursor += 4
    struct.pack_into(">I", file_buf, cursor, 1)
    cursor += 4

    free_list: dict[int, list[int]] = {
        5: [0x0020, 0x0060],
        7: [0x0080],
        8: [0x0100],
        9: [0x0200],
        10: [0x0400],
        11: [0x0800, 0x2800],
        12: [0x3000],
    }
    for width in range(14, 31):
        free_list[width] = [1 << width]

    for width in range(32):
        blocks = free_list.get(width, [])
        struct.pack_into(">I", file_buf, cursor, len(blocks))
        cursor += 4
        for blk_offset in blocks:
            struct.pack_into(">I", file_buf, cursor, blk_offset & 0xFFFFFFFF)
            cursor += 4

    return bytes(file_buf)


def main() -> None:
    parser = argparse.ArgumentParser(description="Build headless macOS DMG .DS_Store")
    parser.add_argument("--output", required=True, help="Output .DS_Store path")
    parser.add_argument("--volume-name", required=True, help="DMG volume name")
    parser.add_argument("--app-name", required=True, help="App bundle name (e.g. iNetwork.app)")
    parser.add_argument("--background-folder", default=".background")
    parser.add_argument("--background-file", default="background.png")
    parser.add_argument("--window-x", type=int, default=200)
    parser.add_argument("--window-y", type=int, default=140)
    parser.add_argument("--window-width", type=int, default=660)
    parser.add_argument("--window-height", type=int, default=428)
    parser.add_argument("--icon-size", type=int, default=128)
    parser.add_argument("--text-size", type=int, default=13)
    parser.add_argument("--app-x", type=int, default=180)
    parser.add_argument("--app-y", type=int, default=220)
    parser.add_argument("--apps-x", type=int, default=480)
    parser.add_argument("--apps-y", type=int, default=220)
    args = parser.parse_args()

    data = build_dmg_ds_store(
        volume_name=args.volume_name,
        background_folder=args.background_folder,
        background_file=args.background_file,
        window_x=args.window_x,
        window_y=args.window_y,
        window_width=args.window_width,
        window_height=args.window_height,
        icon_size=args.icon_size,
        text_size=args.text_size,
        items=[
            (args.app_name, args.app_x, args.app_y),
            ("Applications", args.apps_x, args.apps_y),
        ],
    )

    with open(args.output, "wb") as f:
        f.write(data)
    os.chmod(args.output, 0o444)


if __name__ == "__main__":
    main()
