/// Independent opt-in checks. See docs/validation.md for generation and build.
module large;

import zipady;
import std.conv : to;
import std.exception : enforce;
import std.path : buildPath;
import std.stdio : writeln;

void main(string[] args)
{
    enforce(args.length == 2, "large DIRECTORY");
    string path(string label) { return buildPath(args[1], label ~ ".zip"); }
    foreach (count; [65534, 65535, 65536])
    {
        auto archive = openZip(path(count.to!string));
        scope(exit) archive.close();
        enforce(archive.length == count);
        auto last = archive.requireOne((count - 1).to!string);
        enforce(last is archive.entryAt(count - 1) && !archive.readAll(last).length);
        writeln("count ", archive.length, " OK");
    }
    {
        auto archive = openZip(path("offset"));
        scope(exit) archive.close();
        auto tiny = archive.requireOne("tiny");
        enforce(tiny.localOffset == (1UL << 32) + 123);
        enforce(archive.readAll(tiny) == cast(immutable(ubyte)[]) "ok");
        writeln("offset ", tiny.localOffset, " OK, bytes read ", archive.bytesRead);
    }
    {
        ZipOptions options;
        options.maxExpandedBytes = (1UL << 32) + 1;
        auto archive = openZip(path("expanded"), options);
        scope(exit) archive.close();
        auto cursor = archive.openEntry(archive.requireOne("big"));
        scope(exit) cursor.close();
        auto buffer = new ubyte[256 * 1024];
        ulong total;
        ubyte last;
        while (true)
        {
            auto n = cursor.readInto(buffer);
            if (!n) break;
            last = buffer[n - 1];
            total += n;
        }
        enforce(total == options.maxExpandedBytes && last == '!' && cursor.verified);
        writeln("expanded ", total, " OK, bytes read ", archive.bytesRead);
    }
}
