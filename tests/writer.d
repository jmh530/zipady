module writer_tests;

version (unittest):

import zipady;
import std.exception : assertThrown;
import std.file : remove, tempDir;
import std.path : buildPath;
import std.string : representation;
import std.uuid : randomUUID;

private string fresh() { return buildPath(tempDir(), randomUUID().toString ~ ".zip"); }

unittest
{
    auto path = fresh();
    auto writer = createZip(path);
    scope(exit) remove(path);
    scope(exit) writer.abort();
    writer.commit();
    auto a = openZip(path);
    scope(exit) a.close();
    assert(a.length == 0);
    assertThrown!ZipException(writer.commit());
}

unittest
{
    auto path = fresh();
    auto writer = createZip(path);
    scope(exit) remove(path);
    scope(exit) writer.abort();
    auto original = new ubyte[170_000];
    uint state = 1234;
    foreach (ref b; original)
    {
        state = state * 1664525 + 1013904223;
        b = cast(ubyte)(state >> 24);
    }
    foreach (method; [ZipMethod.store, ZipMethod.deflate])
    {
        writer.add("empty", null, method);
        auto borrowed = original.dup;
        writer.beginEntry("日本語/é", method);
        writer.write(null);
        writer.write(borrowed[0 .. 1]);
        borrowed[0] = 0;
        writer.write(borrowed[1 .. $]);
        borrowed[] = 0;
        writer.finishEntry();
    }
    foreach (level; [0, 1, 9]) writer.add("level", original, ZipMethod.deflate, level);
    writer.commit();
    auto a = openZip(path);
    scope(exit) a.close();
    assert(a.length == 7);
    foreach (e; a.entries)
    {
        auto local = a.local(e);
        assert(!local.descriptorBytes && local.header.versionNeeded == 20);
        assert(e.central.extra.length == 0 && e.central.flags == 0x800);
        if (e.name == "empty") assert(!a.readAll(e).length);
        else assert(a.readAll(e) == original);
    }
    assert(a.findAll("日本語/é").length == 2);
}

unittest
{
    import std.array : replicate;
    auto longName = "a".replicate(ushort.max + 1);
    foreach (operation; [
        delegate(ZipWriter w) { w.beginEntry(longName); },
        delegate(ZipWriter w) { w.beginEntry(""); },
        delegate(ZipWriter w) { w.beginEntry("a\xff"); },
        delegate(ZipWriter w) { w.beginEntry("a\0b"); },
        delegate(ZipWriter w) { w.beginEntry("a", ZipMethod.deflate, 10); },
        delegate(ZipWriter w) { w.beginEntry("a", ZipMethod.store, 1); },
        delegate(ZipWriter w) { w.write(null); },
        delegate(ZipWriter w) { w.finishEntry(); },
        delegate(ZipWriter w) { w.beginEntry("a"); w.beginEntry("b"); },
        delegate(ZipWriter w) { w.beginEntry("a"); w.commit(); },
        delegate(ZipWriter w) { w.beginEntry("a"); w.abort(); w.finishEntry(); }
    ])
    {
        auto path = fresh();
        auto writer = createZip(path);
        scope(exit) remove(path);
        scope(exit) writer.abort();
        writer.add("first", "done".representation);
        assertThrown!ZipException(operation(writer));
        assertThrown!ZipException(writer.commit());
        assertThrown!ZipException(openZip(path));
    }
}
