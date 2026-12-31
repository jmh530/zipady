/// A caller can process both byte streams with a reusable buffer and no D GC
/// allocation inside the loop. CRC and length checking belong to EntryCursor.
module buffers;

import zipady;
import std.exception : enforce;
import std.stdio : writeln;

private ZipStatus countBytes(Cursor)(Cursor cursor, scope ubyte[] buffer,
    out ulong total) @safe nothrow @nogc
{
    if (!buffer.length) return ZipStatus.bufferTooSmall;
    while (true)
    {
        size_t n;
        auto status = cursor.tryReadInto(buffer, n);
        if (status != ZipStatus.ok || !n) return status;
        total += n;
    }
}

void inspectBuffers(ZipArchive archive, const ZipEntry entry) @safe
{
    auto raw = archive.openCompressed(entry);
    scope(exit) raw.close();
    auto decoded = archive.openEntry(entry);
    scope(exit) decoded.close();
    ubyte[4096] scratch;
    ulong wireSize, outputSize;
    enforce(countBytes(raw, scratch[], wireSize) == ZipStatus.ok);
    enforce(countBytes(decoded, scratch[], outputSize) == ZipStatus.ok);
    enforce(wireSize == entry.compressedSize);
    enforce(decoded.verified && outputSize == entry.uncompressedSize);
    writeln(wireSize, " compressed bytes, ", outputSize, " verified decoded bytes");
}

// This consumer's tests must run without access to the library's testdata.
unittest
{
    import std.file : remove, tempDir, write;
    import std.path : buildPath;
    import std.uuid : randomUUID;

    auto path = buildPath(tempDir(), randomUUID().toString ~ ".zip");
    write(path, x"504b0506 00000000 00000000 00000000 00000000 0000");
    scope(exit) remove(path);
    auto archive = openZip(path);
    scope(exit) archive.close();
    assert(archive.length == 0);
    assert(archive.find("missing") is null);
}
