/// One sample of repeated lookups. Run through tools/lookup.py.
module lookup;

import zipady;
import core.memory : GC;
import std.algorithm : min, reverse;
import std.conv : to;
import std.datetime.stopwatch : AutoStart, StopWatch;
import std.exception : enforce;
import std.file : read;
import std.random : Mt19937, randomShuffle;
import std.stdio : writefln;
import std.string : rightJustify;
import std.zip : PhobosZip = ZipArchive;

private struct Query
{
    size_t index;
    string hit, miss;
}

// Construct independent strings so neither reader can match on pointer identity.
private string key(size_t id, size_t width, bool suffix)
{
    auto digits = id.to!string.rightJustify(width, '0');
    if (!suffix) return digits;
    auto reversed = digits.dup;
    reverse(reversed);
    return reversed.idup;
}

private size_t ordinal(T)(T entry)
{
    return entry is null ? 0 : entry.index + 1;
}

private size_t first(ZipEntry[] matches)
{
    return matches.length ? ordinal(matches[0]) : 0;
}

// The warmup checks individual answers. Consume a result on every timed
// call and check the sum after stopping the clock, including in -release.
private void measure(alias lookupKey)(string label, Query[] queries, bool hit)
{
    ulong expected;
    foreach (ref q; queries)
    {
        auto value = hit ? q.index + 1 : 0;
        enforce(lookupKey(q) == value, label ~ ": incorrect result");
        expected += value;
    }

    ulong sum;
    auto collections = GC.profileStats.numCollections;
    auto before = GC.stats.allocatedInCurrentThread;
    auto clock = StopWatch(AutoStart.yes);
    foreach (ref q; queries)
        sum += lookupKey(q);
    clock.stop();
    auto bytes = GC.stats.allocatedInCurrentThread - before;
    auto cycles = GC.profileStats.numCollections - collections;
    enforce(sum == expected, label ~ ": incorrect checksum");
    writefln("%s,%s,%s,%s,%s", label, queries.length, clock.peek.total!"nsecs", bytes, cycles);
}

private void zipadyLookups(ZipArchive archive, Query[] queries, size_t copies)
{
    auto before = archive.bytesRead;
    auto groups = archive.length / copies;
    foreach (i; 0 .. groups)
    {
        auto matches = archive.findAll(archive.entryAt(i).name);
        enforce(matches.length == copies, "Unexpected duplicate count");
        foreach (j, entry; matches)
            enforce(entry is archive.entryAt(i + j * groups), "Wrong duplicate order");
    }
    GC.collect();
    if (copies == 1)
    {
        measure!(q => ordinal(archive.find(q.hit)))("find.hit", queries, true);
        measure!(q => ordinal(archive.find(q.miss)))("find.miss", queries, false);
        measure!(q => ordinal(archive.requireOne(q.hit)))("requireOne.hit", queries, true);
        measure!(q => ordinal(archive.entryAt(q.index)))("entryAt.hit", queries, true);
        measure!(q => first(archive.findAll(q.miss)))("findAll.miss", queries, false);
    }

    // Limit the volume of returned references and the number of exceptions.
    auto batch = queries[0 .. min(queries.length, 1_000_000 / copies)];
    measure!(q => first(archive.findAll(q.hit)))("findAll.hit", batch, true);
    auto errors = queries[0 .. min(1_000, queries.length)];
    if (copies == 1)
        measure!(q => rejected!(ZipStatus.missing)(() => archive.requireOne(q.miss)))(
            "requireOne.miss", errors, false);
    else
    {
        measure!(q => rejected!(ZipStatus.ambiguous)(() => archive.find(q.hit)))(
            "find.duplicate", errors, false);
        measure!(q => rejected!(ZipStatus.ambiguous)(() => archive.requireOne(q.hit)))(
            "requireOne.duplicate", errors, false);
    }
    enforce(archive.bytesRead == before, "Lookup performed file I/O");
}

private size_t rejected(ZipStatus expected)(scope ZipEntry delegate() lookupOne)
{
    try lookupOne();
    catch (ZipException ex)
    {
        enforce(ex.status == expected, "Unexpected lookup status");
        return 0;
    }
    throw new Exception("Expected a lookup error");
}

void main(string[] args)
{
    enforce(args.length == 7, "lookup zipady|phobos ZIP COUNT WIDTH COPIES prefix|suffix");
    const count = args[3].to!size_t;
    const width = args[4].to!size_t;
    const copies = args[5].to!size_t;
    enforce(count && copies && count % copies == 0 && width >= 8 && width <= ushort.max);
    enforce(args[6] == "prefix" || args[6] == "suffix");
    const suffix = args[6] == "suffix";
    const groups = count / copies;
    auto queries = new Query[100_000];
    enforce(queries.length % count == 0);
    foreach (i, ref q; queries)
    {
        auto id = i % groups;
        q = i < groups ? Query(id, key(id, width, suffix), key(id + groups, width, suffix))
                        : queries[id];
    }
    auto rng = Mt19937(123);
    randomShuffle(queries, rng);

    if (args[1] == "zipady")
    {
        auto archive = openZip(args[2]);
        scope(exit) archive.close();
        enforce(archive.length == count);
        zipadyLookups(archive, queries, copies);
    }
    else
    {
        enforce(args[1] == "phobos" && copies == 1);
        auto archive = new PhobosZip(read(args[2]));
        auto directory = archive.directory;
        enforce(directory.length == count);
        GC.collect();
        size_t find(string name)
        {
            auto p = name in directory;
            return p ? ordinal(*p) : 0;
        }
        measure!(q => find(q.hit))("find.hit", queries, true);
        measure!(q => find(q.miss))("find.miss", queries, false);
    }
}
