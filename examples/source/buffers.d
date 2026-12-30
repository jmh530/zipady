/// A caller can process both byte streams with a reusable buffer and no D GC
/// allocation inside the loop. CRC and length checking belong to EntryCursor.
module buffers;

import zipio;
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

void inspectBuffers(ZipArchive archive, ZipEntry entry) @safe
{
    auto raw = archive.openCompressed(entry);
    scope(exit) raw.close();
    auto decoded = archive.openEntry(entry);
    scope(exit) decoded.close();
    ubyte[4096] scratch;
    ulong wireSize, outputSize;
    enforce(countBytes(raw, scratch[], wireSize) == ZipStatus.ok);
    enforce(countBytes(decoded, scratch[], outputSize) == ZipStatus.ok);
    enforce(decoded.verified);
    writeln(wireSize, " compressed bytes, ", outputSize, " verified decoded bytes");
}
