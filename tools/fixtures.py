"""Regenerate offline test vectors. Large archives are always opt-in."""
import argparse
from pathlib import Path
import struct
import zipfile
import zlib

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "testdata"
MAX = 0xffffffff


def le(fmt, *values):
    return struct.pack("<" + fmt, *values)


def raw(data):
    stream = zlib.compressobj(wbits=-15)
    return stream.compress(data) + stream.flush()


def classic(members, order=None, comment=b""):
    """Small hand-framed cases zipfile cannot express. Intentionally permits bad fields."""
    body = bytearray()
    records = []
    for spec in members:
        name = spec.get("name", b"x")
        data = spec.get("data", b"abc")
        method = spec.get("method", 8)
        flags = spec.get("flags", 0)
        desc = spec.get("desc", "")
        local64 = spec.get("local64", False)
        central64 = spec.get("central64", False)
        version = spec.get("version", 45 if local64 or central64 or spec.get("offset64") else 20)
        payload = spec.get("payload", raw(data) if method == 8 else data)
        size = spec.get("size", len(data))
        csize = len(payload)
        crc = spec.get("crc", zlib.crc32(data))
        if desc:
            flags |= 8
        offset = len(body)
        local = spec.get("local", b"")
        central = spec.get("central", b"")
        lc, lu = (0, 0) if desc else (csize, size)
        if local64:
            local += le("HHQQ", 1, 16, lu, lc)
            lc = lu = MAX
        body += le("I5H3I2H", 0x04034b50, version, flags, method, 0, 0,
                   0 if desc else crc, lc, lu, len(name), len(local))
        body += name + local + payload
        if desc:
            if desc.startswith("marked"):
                body += le("I", 0x08074b50)
            body += le("IQQ" if desc.endswith("64") else "III", crc, csize, size)
        body += spec.get("after", b"")
        if central64:
            central += le("HHQQ", 1, 16, size, csize)
            size = csize = MAX
        if spec.get("offset64"):
            central += le("HHQ", 1, 8, offset)
            offset = MAX
        note = spec.get("note", b"")
        records.append(le("I6H3I5H2I", 0x02014b50, 45, version, flags, method, 0, 0,
                          crc, csize, size, len(name), len(central), len(note),
                          0, 0, 0, offset) + name + central + note)
    cd = b"".join(records[i] for i in (order or range(len(records))))
    count = len(records)
    return body + cd + le("I4H2IH", 0x06054b50, 0, 0, count, count,
                          len(cd), len(body), len(comment)) + comment


def zip64_end(base, saturate=False):
    """Add ZIP64 end records to a single-disk archive without a comment."""
    pos = len(base) - 22
    count, size, start = struct.unpack_from("<HII", base, pos + 10)
    end64 = le("IQHHIIQQQQ", 0x06064b50, 44, 45, 45, 0, 0, count, count, size, start)
    locator = le("IIQI", 0x07064b50, 0, pos, 1)
    end = base[pos:]
    if saturate:
        end = le("I4H2IH", 0x06054b50, 0, 0, 65535, 65535, MAX, MAX, 0)
    return base[:pos] + end64 + locator + end


def small():
    OUT.mkdir(exist_ok=True)
    prefix = b"folder/" * 72
    keys = [prefix + bytes([i]) for i in range(31, -1, -1)]
    keys[::7] = [prefix + b"\xff"] * len(keys[::7])
    keys += [b"", b"\0", prefix, prefix + b"\xff\0"]
    (OUT / "name-index.zip").write_bytes(classic([
        dict(name=key, method=0, data=bytes([i])) for i, key in enumerate(keys)
    ]))
    (OUT / "mixed.zip").write_bytes(classic([
        dict(name=b"x", data=b"first", method=0, note=b"note",
             local=le("HHB", 0x1234, 1, 7), central=le("HHB", 0x1234, 1, 8)),
        dict(name=b"x", data=b"second", desc="marked32"),
        dict(name=b"\xff", desc="plain32", offset64=True),
        dict(name=b"forced", desc="marked64", local64=True),
        dict(name=b"both", desc="plain64", local64=True, central64=True),
        dict(name=b"empty", data=b"", method=0),
        dict(name=b"zero", data=b"", desc="marked32"),
        dict(name=b"central", desc="plain64", central64=True),
        dict(name=b"signature", data=bytes.fromhex("ac0a7ad5"), desc="plain32"),
        dict(name=b"realzero", data=bytes.fromhex("9d0ad96d"), method=0),
    ], [1, 0, 2, 3, 4, 5, 6, 7, 8, 9], b"note PK\x05\x06"))
    stream = raw(b"abc")
    for label, spec in {
        "simple": {},
        "benchmark": dict(name=b"selected"),
        "truncated": dict(payload=stream[:-1]),
        "trailing": dict(payload=stream + b"!"),
        "short": dict(size=4),
        "long": dict(size=2),
        "late": dict(crc=0),
        "late-store": dict(method=0, crc=0),
        "empty-bad": dict(data=b"", crc=1),
        "reserved": dict(payload=b"\x07"),
        "encrypted": dict(flags=1),
        "method": dict(method=12),
        "ratio": dict(data=b"z" * 8192),
        "bad-width": dict(desc="plain32", local64=True),
        "offset-wide": dict(desc="marked64", offset64=True),
        "bad-extra": dict(central=b"\x01\x00\xff\xff"),
    }.items():
        (OUT / (label + ".zip")).write_bytes(classic([spec]))
    (OUT / "empty.zip").write_bytes(classic([]))
    (OUT / "comment.zip").write_bytes(classic([], comment=b"x" * 65535))
    # Both decoys end at EOF according to their comment lengths. One points
    # outside the archive, the other points inside a real directory record.
    fake = b"PK\x05\x06" + b"-" * 16 + le("H", 46 + 1 + 22)
    (OUT / "embedded-end.zip").write_bytes(classic([dict(method=0, data=fake)]))
    real = classic([{}])
    fake = le("I4H2IH", 0x06054b50, 0, 0, 1, 1, 46, len(real) - 46, 0)
    (OUT / "comment-end.zip").write_bytes(classic([{}], comment=fake))
    # Both candidates start at the real directory. Only one stops exactly
    # after its last member. The other counts the real end record as data.
    size, start = struct.unpack_from("<II", real, len(real) - 10)
    fake = le("I4H2IH", 0x06054b50, 0, 0, 1, 1, size + 22, start, 0)
    (OUT / "comment-span.zip").write_bytes(classic([{}], comment=fake))
    # Split the second header across a 4 KiB window. Its comment extends
    # past the end of the next window, before a final small record.
    members = [dict(name=b"a", note=bytes(4040)), dict(name=b"b", note=bytes(4096)),
               dict(name=b"c")]
    length, offset = struct.unpack_from("<II", classic(members), -10)
    decoy = le("I4H2IH", 0x06054b50, 0, 0, 3, 3, length + 22, offset, 0)
    (OUT / "comment-windows.zip").write_bytes(classic(members, comment=decoy))
    # Put a second intact directory in a comment. Both interpretations fit.
    copy = real[start:-22]
    second = le("I4H2IH", 0x06054b50, 0, 0, 1, 1, size, len(real), 0)
    (OUT / "ambiguous-directories.zip").write_bytes(classic([{}], comment=copy + second))
    # Two complete empty directories, the second inside the first comment.
    second = le("I4H2IH", 0x06054b50, 0, 0, 0, 0, 0, 22, 0)
    (OUT / "ambiguous-end.zip").write_bytes(classic([], comment=second))
    base = classic([dict(local64=True, central64=True, desc="marked64")])
    (OUT / "zip64.zip").write_bytes(zip64_end(base, saturate=True))
    (OUT / "zip64-optional.zip").write_bytes(zip64_end(base))
    # libarchive's forced ZIP64 mode uses wide descriptors for small members
    # even with ordinary local and central size fields. Include classic peers.
    mixed = classic([
        dict(name=b"empty", data=b"", desc="marked64", version=45),
        dict(name=b"data", desc="marked64", version=45),
        dict(name=b"plain", desc="plain64", version=45),
        dict(name=b"classic", desc="marked32"),
        dict(name=b"short", data=b"", desc="plain32", method=0),
        dict(name=b"wide", data=b"", desc="plain64", method=0),
        dict(name=b"narrow-empty", data=b"", desc="marked32"),
        dict(name=b"wide-padded", data=b"", desc="marked64", version=45, after=b"\0"),
        dict(name=b"narrow-padded", desc="plain32", after=bytes(8)),
    ])
    (OUT / "zip64-descriptors.zip").write_bytes(zip64_end(mixed))
    bad = classic([dict(data=b"", desc="marked64", version=45)])
    bad[bad.index(b"PK\x01\x02") - 8] = 1
    (OUT / "zip64-bad-descriptor.zip").write_bytes(zip64_end(bad))
    # A partial wide descriptor of an empty member has a valid narrow prefix.
    # Build each case before computing offsets so the directory stays intact.
    damaged = []
    for marker in (b"", le("I", 0x08074b50)):
        for method in (0, 8):
            compressed = len(raw(b"")) if method == 8 else 0
            prefix = marker + le("IQ", 0, compressed)
            for suffix in [bytes(n) for n in range(1, 8)] + [le("Q", 1) + b"\0"]:
                damaged.append(dict(data=b"", method=method, flags=8, version=45,
                                    after=prefix + suffix))
    (OUT / "zip64-partial.zip").write_bytes(zip64_end(classic(damaged)))
    (OUT / "offset-empty.zip").write_bytes(classic([
        dict(data=b"", desc="marked64", offset64=True),
        dict(data=b"", desc="plain64", offset64=True, method=0),
    ]))
    # Three input refills. The data depends only on the standard PRNG seed.
    import random
    data = random.Random(456).randbytes(140_000)
    (OUT / "refill.zip").write_bytes(classic([dict(data=data, desc="plain32")]))


def large(path):
    path.mkdir(parents=True, exist_ok=True)
    for count in (65534, 65535, 65536):
        with zipfile.ZipFile(path / f"{count}.zip", "w") as archive:
            for index in range(count):
                archive.writestr(str(index), b"")
    with zipfile.ZipFile(path / "expanded.zip", "w", zipfile.ZIP_DEFLATED) as archive:
        with archive.open("big", "w", force_zip64=True) as member:
            zeros = bytes(1 << 20)
            for _ in range(4096):
                member.write(zeros)
            member.write(b"!")
    # A seek creates a hole on sparse-capable filesystems. On Windows use
    # FSCTL_SET_SPARSE before extending the file.
    with (path / "offset.zip").open("wb") as f:
        import os
        if os.name == "nt":
            import ctypes
            import msvcrt
            handle = ctypes.c_void_p(msvcrt.get_osfhandle(f.fileno()))
            done = ctypes.c_uint()
            if not ctypes.windll.kernel32.DeviceIoControl(
                    handle, 0x900c4, None, 0, None, 0, ctypes.byref(done), None):
                raise ctypes.WinError()
        f.seek((1 << 32) + 123)
        with zipfile.ZipFile(f, "w") as archive:
            archive.writestr("tiny", b"ok")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--large", type=Path)
    args = parser.parse_args()
    if args.large:
        large(args.large)
    else:
        small()
