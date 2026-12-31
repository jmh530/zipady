/// External consumer using the package import only.
module app;

import zipady;
import buffers : inspectBuffers;
import std.exception : enforce;
import std.stdio : writeln;

void main(string[] args) @safe
{
    enforce(args.length == 2 || args.length == 3 ||
        (args.length == 4 && args[3] == "--buffers"), "zipady-consumer FILE [NAME [--buffers]]");
    auto archive = openZip(args[1]);
    scope(exit) archive.close();

    // Inspect duplicates by ordinal without expanding any data.
    if (args.length == 2)
    {
        foreach (entry; archive.entries)
            writeln(entry.index, " ", entry.uncompressedSize, " ", entry.rawName);
        return;
    }

    // Select an unambiguous member and verify it in bounded space.
    const member = archive.requireOne(args[2]);
    if (args.length == 4)
    {
        inspectBuffers(archive, member);
        return;
    }
    auto cursor = archive.openEntry(member);
    scope(exit) cursor.close();
    ubyte[8192] buffer;
    ulong total;
    while (true)
    {
        auto n = cursor.readInto(buffer[]);
        if (!n) break;
        total += n;
    }
    writeln("Verified ", total, " bytes");
}
