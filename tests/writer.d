module writer_tests;

version (unittest):

import zipady;
import std.exception : assertThrown;
import std.file : read, remove, tempDir;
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

// The producer can stop independently of any ZIP error. A scope guard
// must abandon both already copied entries and the partial replacement.
unittest
{
    import std.file : copy;
    auto original = fresh();
    copy("testdata/mixed.zip", original);
    scope(exit) remove(original);
    auto before = read(original);
    auto path = fresh();

    void interruptedSave()
    {
        auto source = openZip(original);
        scope(exit) source.close();
        auto writer = createZip(path, source.comment);
        scope(exit) writer.abort();
        writer.copyCompressed(source, source.entryAt(0));
        writer.beginReplacement(source, source.entryAt(1));
        writer.write("unfinished".representation);
        // An early return skips finishEntry and commit.
    }

    interruptedSave();
    scope(exit) remove(path);
    assertThrown!ZipException(openZip(path));
    assert(read(original) == before);
}

private void compareRaw(ZipArchive a, ZipEntry left, ZipArchive b, ZipEntry right)
{
    auto before = a.openCompressed(left);
    scope(exit) before.close();
    auto after = b.openCompressed(right);
    scope(exit) after.close();
    ubyte[4096] x, y;
    while (true)
    {
        auto n = before.readInto(x[]);
        assert(n == after.readInto(y[]) && x[0 .. n] == y[0 .. n]);
        if (!n) break;
    }
}

// All four descriptor layouts, non-UTF-8 names, different physical order,
// duplicate names, producer-specific attributes and independent extra fields.
unittest
{
    foreach (sample; ["mixed", "zip64-descriptors", "refill", "producers/bsdtar",
            "producers/bsdtar64", "producers/go-stream", "producers/java-stream",
            "producers/python-stream", "producers/infozip64", "producers/7zip"])
    {
        auto a = openZip("testdata/" ~ sample ~ ".zip");
        scope(exit) a.close();
        auto path = fresh();
        auto writer = createZip(path, a.comment);
        scope(exit) remove(path);
        scope(exit) writer.abort();
        foreach (e; a.entries)
        {
            auto start = a.bytesRead;
            a.local(e);
            auto metadata = a.bytesRead - start;
            auto before = a.bytesRead;
            writer.copyCompressed(a, e);
            assert(a.bytesRead - before == metadata + e.compressedSize);
        }
        writer.commit();

        auto b = openZip(path);
        scope(exit) b.close();
        assert(b.comment == a.comment && a.length == b.length);
        foreach (e; a.entries)
        {
            auto f = b.entryAt(e.index);
            assert(e.rawName == f.rawName && e.comment == f.comment);
            assert(e.versionMadeBy == f.versionMadeBy && e.method == f.method);
            assert(e.externalAttributes == f.externalAttributes && e.internalAttributes == f.internalAttributes);
            assert(e.central.modDate == f.central.modDate && e.central.modTime == f.central.modTime);
            auto local = b.local(f);
            assert(!local.descriptorBytes && !(f.central.flags & 8));
            assert(a.local(e).header.modTime == local.header.modTime);
            assert(a.local(e).header.modDate == local.header.modDate);
            if (sample == "mixed" && e.index == 1 || sample == "producers/bsdtar")
            {
                assert(e.central.extra == f.central.extra);
                assert(a.local(e).header.extra == local.header.extra);
            }
            compareRaw(a, e, b, f);
            assert(a.readAll(e) == b.readAll(f));
        }
    }
}

unittest
{
    auto a = openZip("testdata/mixed.zip");
    scope(exit) a.close();
    auto path = fresh();
    auto writer = createZip(path, a.comment);
    scope(exit) remove(path);
    scope(exit) writer.abort();
    writer.copyCompressed(a, a.entryAt(0));
    writer.beginReplacement(a, a.entryAt(1));
    writer.write("changed".representation);
    writer.finishEntry();
    writer.add("added", "new".representation);
    writer.commit();
    auto b = openZip(path);
    scope(exit) b.close();
    assert(b.length == 3);
    compareRaw(a, a.entryAt(0), b, b.entryAt(0));
    assert(b.entryAt(1).method == 0 && b.entryAt(1).comment == "note".representation);
    assert(!b.entryAt(1).central.extra.length); // drop the private field on replacement
    assert(b.local(b.entryAt(1)).header.extra.length == 20); // only the ZIP64 reservation
    assert(b.readAll(b.entryAt(1)) == "changed".representation);
    assert(b.readAll(b.requireOne("added")) == "new".representation);
}

unittest
{
    auto a = openZip("testdata/late.zip");
    scope(exit) a.close();
    auto path = fresh();
    auto writer = createZip(path);
    scope(exit) remove(path);
    scope(exit) writer.abort();
    writer.copyCompressed(a, a.entryAt(0));
    writer.commit();
    auto b = openZip(path);
    scope(exit) b.close();
    compareRaw(a, a.entryAt(0), b, b.entryAt(0));
    assertThrown!ZipException(b.readAll(b.entryAt(0)));
}

unittest
{
    import std.file : copy;
    auto original = fresh();
    copy("testdata/simple.zip", original);
    scope(exit) remove(original);
    auto before = read(original);
    auto a = openZip(original);
    scope(exit) a.close();
    auto other = openZip(original);
    scope(exit) other.close();
    auto encrypted = openZip("testdata/encrypted.zip");
    scope(exit) encrypted.close();
    assertThrown!ZipException(createZip(original));
    foreach (operation; [
        delegate(ZipWriter w) { w.copyCompressed(encrypted, encrypted.entryAt(0)); },
        delegate(ZipWriter w) { w.copyCompressed(other, a.entryAt(0)); },
        delegate(ZipWriter w) { w.beginReplacement(a, other.entryAt(0)); }
    ])
    {
        auto path = fresh();
        auto writer = createZip(path);
        scope(exit) remove(path);
        scope(exit) writer.abort();
        writer.copyCompressed(a, a.entryAt(0));
        assertThrown!ZipException(operation(writer));
        assertThrown!ZipException(writer.commit());
        assertThrown!ZipException(openZip(path));
    }
    assert(read(original) == before);
}
