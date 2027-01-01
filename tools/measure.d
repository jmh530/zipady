/// One process per sample. Measure reads, directory lookup or streaming writes.
module measure;

import zipady;
import std.zip : PhobosZip = ZipArchive;
import std.file : read;
import std.bitmanip : littleEndianToNative;
import std.digest.crc : CRC32;
import std.datetime.stopwatch : StopWatch, AutoStart;
import std.exception : enforce;
import std.stdio : writefln;

version (Windows)
{
    import core.sys.windows.winbase : GetCurrentProcess;
    import core.sys.windows.psapi : PROCESS_MEMORY_COUNTERS, GetProcessMemoryInfo;
    pragma(lib, "psapi");
    ulong peakBytes()
    {
        PROCESS_MEMORY_COUNTERS counters;
        counters.cb = counters.sizeof;
        enforce(GetProcessMemoryInfo(GetCurrentProcess(), &counters, counters.cb) != 0);
        return counters.PeakWorkingSetSize;
    }
}
else version (linux)
{
    // VmHWM is scoped to this executable. ru_maxrss can include the
    // launcher's memory usage between fork and exec.
    ulong peakBytes()
    {
        import std.stdio : File;
        import std.string : split;
        import std.conv : to;
        foreach (line; File("/proc/self/status").byLine())
        {
            auto fields = line.split();
            if (fields.length >= 2 && fields[0] == "VmHWM:")
                return fields[1].to!ulong * 1024;
        }
        throw new Exception("No process high water mark");
    }
}
else
{
    import core.sys.posix.sys.resource : getrusage, RUSAGE_SELF, rusage;
    ulong peakBytes()
    {
        rusage stats;
        enforce(getrusage(RUSAGE_SELF, &stats) == 0);
        version (OSX)
        {
            // Darwin sys/resource.h exposes the same long as ru_maxrss or
            // the first element of ru_opaque in the POSIX layout. Units are bytes.
            static if (__traits(hasMember, rusage, "ru_maxrss"))
                auto peak = stats.ru_maxrss;
            else
                auto peak = stats.ru_opaque[0];
            enforce(peak > 0, "Missing macOS peak resident size");
            return peak;
        }
        else return stats.ru_maxrss * 1024UL;
    }
}

void main(string[] args)
{
    enforce(args.length == 3 || args.length == 4, "measure zipady|phobos ARCHIVE [LOOKUP_KEY]");
    if (args[1] == "write")
    {
        enforce(args.length == 4, "measure write ARCHIVE MiB");
        return measureWrite(args[2], args[3]);
    }
    if (args.length == 4)
        return measureDirectory(args[1], args[2], args[3]);
    ulong bytes;
    ubyte[] output;
    uint expected;
    auto clock = StopWatch(AutoStart.yes);
    if (args[1] == "zipady")
    {
        auto archive = openZip(args[2]);
        scope(exit) archive.close();
        auto entry = archive.requireOne("selected");
        expected = entry.crc32;
        output = archive.readAll(entry);
        bytes = archive.bytesRead;
    }
    else
    {
        enforce(args[1] == "phobos");
        auto input = read(args[2]);
        bytes = input.length;
        auto archive = new PhobosZip(input);
        auto member = archive.directory["selected"];
        expected = member.crc32;
        auto size = member.expandedSize;
        output = archive.expand(member);
        CRC32 crc;
        crc.put(output);
        enforce(output.length == size && littleEndianToNative!uint(crc.finish()) == expected);
    }
    clock.stop();
    writefln("%s,%s,%s,%s,%s", bytes, peakBytes(), clock.peek.total!"usecs",
        output.length, expected);
}

// Include opening and one lookup. Neither reader expands any member.
private void measureDirectory(string reader, string path, string key)
{
    size_t bytes, count, ordinal;
    auto clock = StopWatch(AutoStart.yes);
    if (reader == "zipady")
    {
        auto archive = openZip(path);
        scope(exit) archive.close();
        count = archive.length;
        ordinal = archive.requireOne(key).index;
        bytes = archive.bytesRead;
    }
    else
    {
        enforce(reader == "phobos");
        auto input = read(path);
        auto archive = new PhobosZip(input);
        count = archive.directory.length;
        ordinal = archive.directory[key].index;
        bytes = input.length;
    }
    clock.stop();
    writefln("%s,%s,%s,%s,%s", bytes, peakBytes(), clock.peek.total!"usecs", count, ordinal);
}

private void measureWrite(string path, string size)
{
    import std.conv : to;
    import std.file : getSize;
    auto mib = size.to!uint;
    auto block = new ubyte[65536];
    foreach (i, ref b; block) b = cast(ubyte) i;
    auto clock = StopWatch(AutoStart.yes);
    auto writer = createZip(path);
    scope(exit) writer.abort();
    writer.beginEntry("data");
    foreach (i; 0 .. mib * 16UL) writer.write(block);
    writer.finishEntry();
    writer.commit();
    clock.stop();
    writefln("%s,%s,%s", getSize(path), peakBytes(), clock.peek.total!"usecs");
}
