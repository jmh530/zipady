/// One process per sample. Measure reads, directory lookup or streaming writes.
module measure;

import zipady;
import std.zip : PhobosZip = ZipArchive, ArchiveMember;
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
    if (args.length > 4 && args[3] == "--parts")
    {
        enforce(args.length >= 6, "measure zipady|phobos ARCHIVE --parts REQUIRED... ABSENT");
        if (args[1] == "zipady")
            return measureParts!true(args[2], args[4 .. $]);
        enforce(args[1] == "phobos");
        return measureParts!false(args[2], args[4 .. $]);
    }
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
        output = verified(archive, member);
    }
    clock.stop();
    writefln("%s,%s,%s,%s,%s", bytes, peakBytes(), clock.peek.total!"usecs",
        output.length, expected);
}

private ubyte[] verified(PhobosZip archive, ArchiveMember member)
{
    // Save the central values before expand reads the local header.
    auto size = member.expandedSize;
    auto expected = member.crc32;
    auto output = archive.expand(member);
    CRC32 crc;
    crc.put(output);
    enforce(output.length == size && littleEndianToNative!uint(crc.finish()) == expected);
    return output;
}

// The Python driver supplies unique names and one absent optional part last.
private void measureParts(bool useZipady)(string path, string[] names)
{
    import std.digest : toHexString;
    import std.digest.sha : sha256Of;

    static if (useZipady) alias Entry = ZipEntry;
    else alias Entry = ArchiveMember;
    auto selected = new Entry[names.length];
    auto outputs = new ubyte[][](names.length - 1);
    auto clock = StopWatch(AutoStart.yes);
    static if (useZipady)
    {
        auto archive = openZip(path);
        Entry lookup(string name) { return archive.find(name); }
    }
    else
    {
        auto input = read(path);
        auto archive = new PhobosZip(input);
        auto directory = archive.directory;
        Entry lookup(string name)
        {
            auto value = name in directory;
            return value ? *value : null;
        }
    }
    static if (useZipady) scope(exit) archive.close();
    auto opened = clock.peek.total!"nsecs";
    foreach (i, name; names)
        selected[i] = lookup(name);
    auto found = clock.peek.total!"nsecs";
    enforce(selected[$ - 1] is null, "Unexpected optional part");
    foreach (i, ref output; outputs)
    {
        auto entry = selected[i];
        enforce(entry !is null, names[i]);
        static if (useZipady) output = archive.readAll(entry);
        else output = verified(archive, entry);
    }
    clock.stop();
    auto elapsed = clock.peek.total!"nsecs";
    auto peak = peakBytes();
    static if (useZipady) auto bytes = archive.bytesRead;
    else auto bytes = input.length;

    // Keep the artificial repetition out of the one-pass time and peak.
    enum passes = 10_000;
    ulong expected, sum;
    foreach (entry; selected)
        if (entry !is null) expected += entry.index + 1;
    auto hot = StopWatch(AutoStart.yes);
    foreach (_; 0 .. passes)
        foreach (name; names)
        {
            auto entry = lookup(name);
            if (entry !is null) sum += entry.index + 1;
        }
    hot.stop();
    enforce(sum == expected * passes, "Repeated lookup mismatch");
    static if (useZipady) enforce(bytes == archive.bytesRead);
    writefln("%s,%s,%s,%s,%s,%s,%s", bytes, peak, opened, found - opened,
        elapsed - found, elapsed, hot.peek.total!"nsecs" / (passes * names.length));
    foreach (i, output; outputs)
        writefln("%s,%s,%s", selected[i].index, output.length, toHexString(sha256Of(output)));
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
