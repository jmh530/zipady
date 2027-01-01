/// Exercise the public import from a separate DUB package.
module api_test;

version (unittest):

import zipady;

// Keep file creation outside the @safe consumer. Phobos supplies an
// independent archive without relying on the library's test directory.
unittest
{
    import std.file : remove, tempDir, write;
    import std.path : buildPath;
    import std.string : representation;
    import std.uuid : randomUUID;
    import std.zip : ArchiveMember, CompressionMethod, PhobosZip = ZipArchive;

    auto member = new ArchiveMember;
    member.name = "sample.txt";
    member.expandedData("abc".dup.representation);
    member.compressionMethod = CompressionMethod.deflate;
    auto source = new PhobosZip;
    source.addMember(member);
    auto path = buildPath(tempDir(), randomUUID().toString ~ ".zip");
    write(path, source.build());
    scope(exit) remove(path);
    checkReader(path);
}

private const(ZipEntry) selectMember(const ZipArchive archive) @safe
{
    assert(archive.length == 1);
    const entry = archive.entryAt(0);
    assert(archive.entries[0] is entry);
    assert(archive.find(entry.rawName) is entry);
    assert(archive.findAll(entry.name)[0] is entry);
    assert(archive.requireOne(entry.rawName) is entry);
    return archive.requireOne("sample.txt");
}

private void checkReader(string path) @safe
{
    auto options = ZipOptions(maxAllocation: 3, maxExpandedBytes: 3);
    ZipArchive archive = openZip(path, options);
    scope(exit) archive.close();
    // The archive owns a copy of the limits, including both exact boundaries.
    options.maxAllocation = 0;
    options.maxExpandedBytes = 0;
    const member = selectMember(archive);
    ZipEntry[] matches = archive.findAll(member.rawName);
    assert(matches[0] is member);
    matches[0] = null;
    assert(archive.find(member.name) is member);

    ZipHeader central = member.central;
    ZipLocal local = archive.local(member);
    assert(central.method == 8 && local.header.rawName == central.rawName);
    assert(local.payloadOffset > member.localOffset);
    ubyte[] output = archive.readAll(member);
    assert(output == [97, 98, 99]);
    ubyte[4] buffer = 42;
    assert(archive.readAllInto(member, buffer[]) == 3);
    assert(buffer[0 .. 3] == output && buffer[3] == 42);

    // Adding an internal overload must not break inferred 0.1 delegates.
    auto openRaw = &archive.openCompressed;
    CompressedCursor raw = openRaw(member);
    scope(exit) raw.close();
    EntryCursor decoded = archive.openEntry(member);
    scope(exit) decoded.close();
    assert(decoded.readInto(buffer[0 .. 1]) == 1 && !decoded.verified);
    assert(raw.readInto(buffer[]) > 0);
    decoded.verifyRemaining();
    assert(decoded.verified);
    archive.close();
    assert(archive.closed && member.name == "sample.txt");
    size_t n = 42;
    assert(raw.tryReadInto(buffer[], n) == ZipStatus.closed && n == 0);
    assert(decoded.tryReadInto(buffer[], n) == ZipStatus.closed && n == 0);
    assert(decoded.verified);

    auto reopened = openZip(path);
    scope(exit) reopened.close();
    try reopened.readAll(member);
    catch (ZipException ex)
    {
        assert(ex.status == ZipStatus.stale);
        return;
    }
    assert(false, "A closed snapshot's member was accepted by a new archive");
}
