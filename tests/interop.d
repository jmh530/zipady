/// Generate output for an independent reader, then verify it with Zipady.
module interop;

import zipady;
import rewrite : replaceMember;
import std.conv : to;
import std.exception : enforce;
import std.stdio : File;
import std.string : representation;

void main(string[] args)
{
    enum usage = "interop small|expanded|offset OUTPUT, count OUTPUT N, copy OUTPUT INPUT or replace OUTPUT INPUT INDEX CONTENTS";
    enforce(args.length >= 3, usage);
    auto mode = args[1], path = args[2];
    uint count;
    switch (mode)
    {
        case "replace": enforce(args.length == 6, usage); break;
        case "copy": enforce(args.length == 4, usage); break;
        case "count":
            enforce(args.length == 4, usage);
            count = args[3].to!uint;
            break;
        case "small", "expanded", "offset": enforce(args.length == 3, usage); break;
        default: throw new Exception(usage);
    }
    if (mode == "replace")
    {
        auto input = File(args[5], "rb");
        replaceMember(args[3], path, args[4].to!size_t, input.byChunk(65536));
    }
    else if (mode == "copy")
    {
        auto source = openZip(args[3]);
        scope(exit) source.close();
        auto w = createZip(path, source.comment);
        scope(exit) w.abort();
        foreach (i; 0 .. source.length) w.copyCompressed(source, source.entryAt(i));
        w.commit();
    }
    else
    {
        auto w = createZip(path, "archive".representation);
        scope(exit) w.abort();
        switch (mode)
        {
            case "small":
                w.add("empty", null);
                w.add("é", "one".representation, ZipMethod.store);
                w.add("é", "two".representation);
                w.beginEntry("rows");
                foreach (i; 0 .. 1_000_000) w.write("row\n".representation);
                w.finishEntry();
                break;
            case "count":
                foreach (i; 0 .. count)
                    w.add(i.to!string, null, ZipMethod.store);
                break;
            case "expanded":
                auto chunk = new ubyte[1 << 20];
                w.beginEntry("big", ZipMethod.deflate, 1);
                foreach (i; 0 .. 4096) w.write(chunk);
                w.write("!".representation);
                w.finishEntry();
                break;
            case "offset":
                // Cross 4 GiB with two independently classic-sized members.
                auto chunk = new ubyte[1 << 20];
                foreach (name; ["a", "b"])
                {
                    w.beginEntry(name, ZipMethod.store);
                    foreach (i; 0 .. 2048) w.write(chunk);
                    w.finishEntry();
                }
                w.add("tiny", "ok".representation);
                break;
            default: throw new Exception("Unknown writer case");
        }
        w.commit();
    }

    ZipOptions options;
    options.maxExpandedBytes = (1UL << 32) + 1;
    auto result = openZip(path, options);
    scope(exit) result.close();
    foreach (i; 0 .. result.length)
    {
        auto cursor = result.openEntry(result.entryAt(i));
        scope(exit) cursor.close();
        cursor.verifyRemaining();
    }
}
