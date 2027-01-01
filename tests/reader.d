/// Compiled only by the root DUB unittest configuration.
module reader_tests;

version (unittest):

import zipady;
import std.exception : assertThrown;

private string fixture(string label) @safe { return "testdata/" ~ label ~ ".zip"; }

// These application files have unique ASCII names. Match every member by
// name and position, including empty directory records in the EPUB and JAR.
unittest
{
    import std.file : read;
    import std.zip : PhobosZip = ZipArchive;

    void check(string file, size_t count, string required)
    {
        auto path = "testdata/applications/" ~ file;
        auto expected = new PhobosZip(read(path));
        auto archive = openZip(path);
        scope(exit) archive.close();
        assert(archive.length == count && expected.directory.length == count, file);
        assert(archive.requireOne(required).uncompressedSize > 0, file);
        foreach (i, entry; archive.entries)
        {
            auto member = expected.directory[entry.name];
            assert(member.index == i && entry.index == i, entry.name);
            // Phobos expand can replace the central CRC with a local zero.
            assert(entry.crc32 == member.crc32, entry.name);
            assert(entry.uncompressedSize == member.expandedSize, entry.name);
            assert(archive.readAll(entry) == expected.expand(member), entry.name);
        }
    }

    check("rain.xlsx", 42, "xl/worksheets/sheet1.xml");
    check("notes.docx", 11, "word/document.xml");
    check("stations.ods", 5, "content.xml");
    check("notes.epub", 9, "content.opf");
    check("stations.jar", 35, "META-INF/MANIFEST.MF");
}

// Independent producer output. These archives put the local records in
// directory order without padding. Check each boundary against the file.
unittest
{
    import std.array : replicate;
    import std.file : read;

    void checkProducer(string label, uint[5] descriptors)
    {
        auto path = fixture("producers/" ~ label);
        auto bytes = cast(ubyte[]) read(path);
        auto a = openZip(path);
        scope(exit) a.close();
        auto accent = label == "bsdtar" ? "caf\x82.txt" : "caf\u00e9.txt";
        string[5] names = ["folder/", "empty", "data.txt", accent, "binary"];
        // Preserve the original producer payload across package renames.
        string[5] content = ["", "", "zipio\n".replicate(1024), "utf-8", "\x00\x80\xff"];
        assert(a.length == names.length, label);
        foreach (i, name; names)
        {
            auto e = a.requireOne(name);
            auto info = a.local(e);
            assert(info.header.rawName == cast(const(ubyte)[]) name, label);
            if (name == accent)
                assert(((e.central.flags & 0x800) != 0) == (label != "bsdtar"), label);
            if (label == "go-stream")
            {
                assert(e.method == (name == "folder/" || name == "binary" ? 0 : 8), label);
                assert(((e.central.flags & 0x800) != 0) == (name == accent), label);
            }
            if (label == "java-stream")
            {
                assert(e.method == 8, label);
                assert((e.central.flags & 0x800) != 0, label);
            }
            if (label == "infozip64")
            {
                assert(info.header.compressed32 == uint.max && info.header.uncompressed32 == uint.max);
                assert(e.central.compressed32 == e.compressedSize && e.central.uncompressed32 == uint.max);
            }
            if (descriptors[i] == 24)
            {
                assert(e.central.uncompressed32 == e.uncompressedSize, label);
                assert(info.header.uncompressed32 == (label == "python-stream" ? uint.max : 0), label);
            }
            assert(info.descriptorBytes == descriptors[i], label);
            assert(a.readAll(e) == cast(const(ubyte)[]) content[i], label);

            auto raw = a.openCompressed(e);
            scope(exit) raw.close();
            auto pos = e.localOffset + 30 + name.length + info.header.extra.length;
            assert(pos == info.payloadOffset, label);
            ubyte[7] buffer;
            while (true)
            {
                auto n = raw.readInto(buffer[]);
                if (!n) break;
                assert(buffer[0 .. n] == bytes[pos .. pos + n], label);
                pos += n;
            }
            assert(pos == info.payloadOffset + e.compressedSize, label);
            if (descriptors[i])
                assert(bytes[pos .. pos + 4] == x"504b0708", label);
            pos += descriptors[i];
            if (e.index + 1 < a.length)
                assert(pos == a.entryAt(e.index + 1).localOffset, label);
            else
                assert(bytes[pos .. pos + 4] == x"504b0102", label);
        }
    }

    foreach (label; ["7zip", "infozip", "infozip64", "phobos64"])
        checkProducer(label, [0, 0, 0, 0, 0]);
    checkProducer("bsdtar", [0, 16, 16, 16, 16]);
    checkProducer("bsdtar64", [0, 24, 24, 24, 24]);
    checkProducer("dotnet-stream", [0, 0, 16, 16, 16]);
    checkProducer("python-stream", [16, 24, 24, 16, 16]);
    checkProducer("go-stream", [0, 16, 16, 16, 16]);
    checkProducer("java-stream", [16, 16, 16, 16, 16]);
}

private void expect(ZipStatus code, scope void delegate() @safe action) @safe
{
    try action();
    catch (ZipException e)
    {
        assert(e.status == code, e.msg);
        return;
    }
    assert(false, "Missing ZipException");
}

@safe unittest
{
    auto a = openZip(fixture("name-index"));
    scope(exit) a.close();
    const index = a;
    auto entries = index.entries;
    assert(entries.length == 36);
    foreach (e; entries)
    {
        // Use an independent caller buffer and compare with a linear scan.
        auto key = e.rawName.dup;
        auto matches = index.findAll(key);
        size_t n;
        foreach (candidate; entries)
            if (candidate.rawName == key)
                assert(matches[n++] is candidate);
        assert(n == matches.length);
        if (n == 1)
            assert(index.requireOne(e.name) is e);
        else
        {
            assert(n == 5);
            expect(ZipStatus.ambiguous, { index.find(key); });
        }
        assert(a.readAll(e) == [cast(ubyte) e.index]);
    }
    assert(index.requireOne("").index == 32);
    assert(index.requireOne("\0").index == 33);
    auto tooLong = new ubyte[ushort.max + 1];
    assert(index.find(tooLong) is null && !index.findAll(tooLong).length);
}

// This code must compile with both compilers, including all error paths.
private ZipStatus consume(EntryCursor stream, CompressedCursor raw) @safe nothrow @nogc
{
    ubyte[1] b;
    size_t n;
    ZipStatus s;
    do s = raw.tryReadInto(b[], n); while (s == ZipStatus.ok && n);
    if (s != ZipStatus.ok) return s;
    do s = stream.tryReadInto(b[], n); while (s == ZipStatus.ok && n);
    raw.close();
    stream.close();
    return s;
}

@safe unittest
{
    auto a = openZip(fixture("mixed"));
    scope(exit) a.close();
    assert(a.length == 10 && a.comment == cast(immutable(ubyte)[]) "note PK\x05\x06");
    auto xs = a.findAll("x");
    assert(xs.length == 2 && xs[0] is a.entryAt(0) && xs[1] is a.entryAt(1));
    assert(xs[0].localOffset > xs[1].localOffset);
    assert(a.readAll(xs[0]) == cast(immutable(ubyte)[]) "second");
    assert(a.readAll(xs[1]) == cast(immutable(ubyte)[]) "first");
    assert(a.local(xs[1]).header.extra[$-1] == 7 && xs[1].central.extra[$-1] == 8);
    assert(xs[1].comment == cast(immutable(ubyte)[]) "note");
    auto entries = a.entries;
    entries[0] = null;
    assert(a.entryAt(0) is xs[0]);
    assert(a.find("X") is null && !a.findAll("none").length);
    expect(ZipStatus.missing, { a.requireOne("none"); });
    expect(ZipStatus.missing, { a.entryAt(10); });
    expect(ZipStatus.ambiguous, { a.find("x"); });
    expect(ZipStatus.ambiguous, { a.requireOne("x"); });
    auto other = openZip(fixture("mixed"));
    auto stale = other.entryAt(0);
    other.close();
    expect(ZipStatus.stale, { a.readAll(stale); });
    expect(ZipStatus.stale, { a.openCompressed(null); });
    assert(a.requireOne("\xff").rawName == [255]);
    assert(a.requireOne(a.entryAt(2).rawName) is a.entryAt(2));
    foreach (i, length; [16, 0, 12, 24, 20, 0, 16, 20, 12, 0])
    {
        auto e = a.entryAt(i);
        assert(a.local(e).descriptorBytes == length);
        assert(a.readAll(e).length == e.uncompressedSize);
    }
    assert(a.requireOne("signature").crc32 == 0x08074b50);
    assert(a.requireOne("realzero").crc32 == 0);
}

@safe unittest
{
    auto a = openZip(fixture("mixed"));
    scope(exit) a.close();
    const index = a;
    const entries = index.entries;
    auto matches = index.findAll("x");
    auto comment = a.comment;
    auto before = a.bytesRead;
    a.close();
    a.close();
    assert(index.closed && index.bytesRead == before && index.comment == comment);
    assert(matches[0] is entries[0] && matches[1] is entries[1]);
    assert(entries[1].name == "x" && entries[1].central.extra[$ - 1] == 8);
    assert(entries[1].comment == cast(immutable(ubyte)[]) "note");
    expect(ZipStatus.closed, { auto n = index.length; });
    expect(ZipStatus.closed, { auto copy = index.entries; });
    expect(ZipStatus.closed, { index.entryAt(0); });
    expect(ZipStatus.closed, { index.find("missing"); });
    expect(ZipStatus.closed, { index.findAll("x"); });
    expect(ZipStatus.closed, { index.requireOne("forced"); });
    expect(ZipStatus.closed, { a.local(entries[1]); });
    expect(ZipStatus.closed, { a.openCompressed(entries[1]); });
}

@safe unittest
{
    auto mixed = openZip(fixture("zip64-descriptors"));
    scope(exit) mixed.close();
    foreach (i, length; [24, 24, 20, 16, 12, 20, 16, 24, 12])
    {
        auto entry = mixed.entryAt(i);
        assert(mixed.local(entry).descriptorBytes == length);
        assert(mixed.readAll(entry).length == entry.uncompressedSize);
    }
    auto empty = openZip(fixture("offset-empty"));
    scope(exit) empty.close();
    assert(empty.local(empty.entryAt(0)).descriptorBytes == 24);
    assert(empty.local(empty.entryAt(1)).descriptorBytes == 20);
    auto bad = openZip(fixture("zip64-bad-descriptor"));
    scope(exit) bad.close();
    expect(ZipStatus.invalid, { bad.openCompressed(bad.entryAt(0)); });
    expect(ZipStatus.invalid, { bad.readAll(bad.entryAt(0)); });
}

@safe unittest
{
    auto a = openZip(fixture("zip64-partial"));
    scope(exit) a.close();
    // Both markers and methods, with 1..7 trailing size bytes or a bad size
    // followed by padding. Only selection should fail.
    assert(a.length == 32);
    foreach (e; a.entries)
    {
        expect(ZipStatus.invalid, { a.local(e); });
        expect(ZipStatus.invalid, { a.openCompressed(e); });
        expect(ZipStatus.invalid, { a.readAll(e); });
    }
}

@safe unittest
{
    auto offset = openZip(fixture("offset-wide"));
    scope(exit) offset.close();
    assert(offset.local(offset.entryAt(0)).descriptorBytes == 24);
    foreach (label; ["zip64", "zip64-optional"])
    {
        auto archive = openZip(fixture(label));
        scope(exit) archive.close();
        auto entry = archive.requireOne("x");
        assert(archive.local(entry).descriptorBytes == 24);
        assert(entry.central.compressed32 == uint.max);
        assert(archive.readAll(entry) == cast(immutable(ubyte)[]) "abc");
    }
}

unittest
{
    import std.file : read;
    import core.memory : GC;
    auto a = openZip(fixture("refill"));
    scope(exit) a.close();
    // Even an empty slice into the search window would keep it alive.
    assert(a.comment is null);
    auto e = a.entryAt(0);
    auto bytes = cast(ubyte[]) read(fixture("refill"));
    auto start = a.local(e).payloadOffset;
    auto raw = a.openCompressed(e);
    auto decoded = a.openEntry(e);
    scope(exit) { raw.close(); decoded.close(); }
    auto expected = a.readAll(e);
    assert(expected.length == 140_000 && e.compressedSize > 131_072);
    ubyte[997] dst;
    size_t pos, wire;
    assert(decoded.readInto(dst[0 .. 1]) == 1 && dst[0] == expected[0]);
    ++pos;
    GC.collect();
    while (true)
    {
        size_t n;
        assert(raw.tryReadInto(dst[], n) == ZipStatus.ok);
        assert(dst[0 .. n] == bytes[start + wire .. start + wire + n]);
        wire += n;
        auto got = decoded.readInto(dst[]);
        assert(dst[0 .. got] == expected[pos .. pos + got]);
        pos += got;
        if (!n && !got) break;
    }
    assert(decoded.verified && pos == expected.length && wire == e.compressedSize);
}

@safe unittest
{
    auto a = openZip(fixture("mixed"));
    scope(exit) a.close();
    auto first = a.openEntry(a.entryAt(0));
    auto second = a.openEntry(a.entryAt(1));
    auto raw = a.openCompressed(a.requireOne("forced"));
    scope(exit) { first.close(); second.close(); raw.close(); }
    ubyte[1] b;
    assert(first.readInto(null) == 0 && !first.verified);
    foreach (i; 0 .. 5)
    {
        assert(first.readInto(b[]) == 1 && b[0] == "second"[i]);
        assert(second.readInto(b[]) == 1 && b[0] == "first"[i]);
        assert(raw.readInto(b[]) == 1 && b[0] == x"4b4c4a0600"[i]);
    }
    assert(!raw.readInto(b[]));
    assert(second.readInto(b[]) == 0 && second.verified);
    first.verifyRemaining();
    assert(first.verified && !first.readInto(b[]));
    auto empty = a.openEntry(a.requireOne("zero"));
    assert(!empty.verified && !empty.readInto(b[]) && empty.verified);
    empty.close();
    auto e = a.requireOne("both");
    assert(consume(a.openEntry(e), a.openCompressed(e)) == ZipStatus.ok);
    auto pending = a.openEntry(e);
    a.close();
    size_t n;
    assert(pending.tryReadInto(b[], n) == ZipStatus.closed && !n);
    pending.close();
    expect(ZipStatus.closed, { a.openEntry(e); });
}

@safe unittest
{
    foreach (label; ["late", "late-store"])
    {
        auto a = openZip(fixture(label));
        scope(exit) a.close();
        auto e = a.entryAt(0);
        auto cursor = a.openEntry(e);
        ubyte[3] b;
        assert(cursor.readInto(b[]) == 3 && b[] == cast(immutable(ubyte)[]) "abc");
        assert(!cursor.verified);
        expect(ZipStatus.crcMismatch, { cursor.verifyRemaining(); });
        size_t n;
        assert(cursor.tryReadInto(b[], n) == ZipStatus.crcMismatch && !n);
        cursor.close();
        auto early = a.openEntry(e);
        auto before = a.bytesRead;
        early.close();
        assert(a.bytesRead == before && !early.verified);
        expect(ZipStatus.closed, { early.verifyRemaining(); });
        auto raw = a.openCompressed(e);
        while (raw.readInto(b[])) {}
        raw.close();
        expect(ZipStatus.crcMismatch, { a.readAll(e); });
    }
    foreach (label, status; [
        "truncated": ZipStatus.deflate,
        "trailing": ZipStatus.sizeMismatch,
        "short": ZipStatus.sizeMismatch,
        "long": ZipStatus.sizeMismatch,
        "reserved": ZipStatus.deflate,
        "empty-bad": ZipStatus.crcMismatch,
        "bad-width": ZipStatus.invalid,
        "method": ZipStatus.unsupported,
        "encrypted": ZipStatus.unsupported])
    {
        auto a = openZip(fixture(label));
        scope(exit) a.close();
        expect(status, { a.readAll(a.entryAt(0)); });
    }
    assertThrown!ZipException(openZip(fixture("bad-extra")));
    foreach (label; ["empty", "comment"])
    {
        auto a = openZip(fixture(label));
        scope(exit) a.close();
        assert(!a.length);
        a.close();
        if (label == "empty")
            assert(a.comment is null);
        else
        {
            assert(a.comment.length == ushort.max);
            foreach (b; a.comment) assert(b == 'x');
        }
    }
}

@safe unittest
{
    auto embedded = openZip(fixture("embedded-end"));
    scope(exit) embedded.close();
    assert(embedded.readAll(embedded.requireOne("x")) ==
        cast(immutable(ubyte)[]) "PK\x05\x06----------------E\x00");

    auto commented = openZip(fixture("comment-end"));
    scope(exit) commented.close();
    assert(commented.comment.length == 22);
    assert(commented.readAll(commented.requireOne("x")) == cast(immutable(ubyte)[]) "abc");
    ZipOptions options;
    options.maxEntries = 1;
    options.maxDirectoryBytes = 47;
    auto exact = openZip(fixture("comment-span"), options);
    scope(exit) exact.close();
    assert(exact.comment.length == 22);
    assert(exact.readAll(exact.requireOne("x")) == cast(immutable(ubyte)[]) "abc");
    auto windows = openZip(fixture("comment-windows"));
    scope(exit) windows.close();
    assert(windows.length == 3 && windows.comment.length == 22);
    assert(windows.readAll(windows.entryAt(2)) == cast(immutable(ubyte)[]) "abc");
    options.maxDirectoryBytes = 4096;
    options.maxEntries = 3;
    expect(ZipStatus.limit, { openZip(fixture("comment-windows"), options); });
    options.maxDirectoryBytes = 9000;
    options.maxEntries = 2;
    expect(ZipStatus.limit, { openZip(fixture("comment-windows"), options); });
    expect(ZipStatus.invalid, { openZip(fixture("ambiguous-directories")); });
    expect(ZipStatus.invalid, { openZip(fixture("ambiguous-end")); });
}

@safe unittest
{
    expect(ZipStatus.invalid, { openZip("testdata/simple.zip\0ignored"); });
    version (Windows)
        expect(ZipStatus.invalid, { openZip("bad-\xff.zip"); });

    ZipOptions options;
    options.maxEntries = 0;
    expect(ZipStatus.limit, { openZip(fixture("simple"), options); });
    options.maxEntries = 1;
    options.maxDirectoryBytes = 46;
    expect(ZipStatus.limit, { openZip(fixture("simple"), options); });
    options.maxDirectoryBytes = 47;
    options.maxAllocation = 2;
    auto a = openZip(fixture("simple"), options);
    scope(exit) a.close();
    auto e = a.entryAt(0);
    expect(ZipStatus.limit, { a.readAll(e); });
    ubyte[4] b = 9;
    assert(a.readAllInto(e, b[]) == 3 && b[] == [97, 98, 99, 9]);
    b[] = 42;
    expect(ZipStatus.bufferTooSmall, { a.readAllInto(e, b[0 .. 2]); });
    assert(b[] == [42, 42, 42, 42]);
    options.maxExpandedBytes = 2;
    auto small = openZip(fixture("simple"), options);
    scope(exit) small.close();
    expect(ZipStatus.limit, { small.openEntry(small.entryAt(0)); });
    options.maxExpandedBytes = 8192;
    options.maxExpansionRatio = 2;
    auto ratio = openZip(fixture("ratio"), options);
    scope(exit) ratio.close();
    expect(ZipStatus.limit, { ratio.openEntry(ratio.entryAt(0)); });
    ratio.openCompressed(ratio.entryAt(0)).close();
}

@safe unittest
{
    // A zero byte limit allows empty output. The expansion limit still
    // applies when the caller supplies the destination.
    auto zero = ZipOptions(maxAllocation: 0, maxExpandedBytes: 0);
    auto mixed = openZip(fixture("mixed"), zero);
    scope(exit) mixed.close();
    foreach (name; ["empty", "zero"])
    {
        auto entry = mixed.requireOne(name);
        assert(mixed.readAll(entry).length == 0);
        assert(mixed.readAllInto(entry, null) == 0);
    }
    auto data = mixed.requireOne("forced");
    ubyte[3] dst = 42;
    expect(ZipStatus.limit, { mixed.readAllInto(data, dst[]); });
    assert(dst[] == [42, 42, 42]);
    mixed.openCompressed(data).close();

    // Only a zero ratio disables its check. Use the actual wire size so
    // the boundary stays valid across fixture compression builds.
    auto options = ZipOptions(maxExpandedBytes: 8192, maxExpansionRatio: 0);
    auto unlimited = openZip(fixture("ratio"), options);
    scope(exit) unlimited.close();
    auto entry = unlimited.entryAt(0);
    assert(unlimited.readAll(entry).length == 8192);
    auto minimum = (8192 + entry.compressedSize - 1) / entry.compressedSize;
    assert(minimum > 1);
    options.maxExpansionRatio = minimum;
    auto exact = openZip(fixture("ratio"), options);
    scope(exit) exact.close();
    assert(exact.readAll(exact.entryAt(0)).length == 8192);
    options.maxExpansionRatio = minimum - 1;
    auto below = openZip(fixture("ratio"), options);
    scope(exit) below.close();
    expect(ZipStatus.limit, { below.openEntry(below.entryAt(0)); });
}

unittest
{
    import std.file : read, write, remove, tempDir;
    import std.path : buildPath;
    import std.uuid : randomUUID;
    auto path = buildPath(tempDir(), randomUUID().toString ~ ".zip");
    expect(ZipStatus.io, { openZip(path); });
    auto bytes = cast(ubyte[]) read(fixture("simple"));
    scope(exit) remove(path);
    // All strict prefixes lack a complete end record.
    foreach (i; 0 .. bytes.length)
    {
        write(path, bytes[0 .. i]);
        assertThrown!ZipException(openZip(path));
    }
    foreach (i; [0, 6, 8, 14, 18, 22, 26, 30])
    {
        auto copy = bytes.dup;
        copy[i] ^= 1;
        write(path, copy);
        auto a = openZip(path);
        scope(exit) a.close();
        assertThrown!ZipException(a.openCompressed(a.entryAt(0)));
    }
    import std.algorithm.searching : countUntil;
    bytes = cast(ubyte[]) read(fixture("mixed"));
    auto cd = bytes.countUntil(cast(ubyte[]) x"504b0102");
    assert(cd > 0);
    // The second entry starts at zero. Make the first point there too.
    bytes[cd + 42 .. cd + 46] = 0;
    write(path, bytes);
    assertThrown!ZipException(openZip(path));

    bytes = cast(ubyte[]) read(fixture("zip64"));
    auto end64 = bytes.length - 22 - 20 - 56;
    auto directory = bytes.countUntil(cast(ubyte[]) x"504b0102");
    // Saturated locator target, record size, directory size, directory offset,
    // member compressed size, and a nonzero disk number.
    foreach (i; [end64 + 64, end64 + 4, end64 + 40, end64 + 48,
            directory + 46 + 1 + 4 + 8, end64 + 16])
    {
        auto copy = bytes.dup;
        copy[i .. i + 8] = 0xff;
        write(path, copy);
        assertThrown!ZipException(openZip(path));
    }
    // Damage the descriptor or a local ZIP64 field. Selection must fail
    // before even the raw payload can be accessed.
    foreach (i; [directory - 24, directory - 20, directory - 16, directory - 1,
            18, 22, 33, 35])
    {
        auto copy = bytes.dup;
        copy[i] ^= 1;
        write(path, copy);
        auto a = openZip(path);
        scope(exit) a.close();
        assertThrown!ZipException(a.openCompressed(a.entryAt(0)));
    }
}
