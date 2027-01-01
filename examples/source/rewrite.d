/// Use only the public Zipady import. Replacement data can come from
/// any input range of borrowed byte slices, including a file's byChunk.
module rewrite;

import zipady;

void replaceMember(Chunks)(string original, string destination, size_t index, Chunks chunks)
{
    auto source = openZip(original);
    scope(exit) source.close();
    const target = source.entryAt(index);
    auto writer = createZip(destination, source.comment);
    scope(exit) writer.abort();

    foreach (i; 0 .. source.length)
    {
        const entry = source.entryAt(i);
        if (entry is target)
        {
            writer.beginReplacement(source, entry);
            foreach (chunk; chunks) writer.write(chunk);
            writer.finishEntry();
        }
        else writer.copyCompressed(source, entry);
    }
    writer.commit();
}

unittest
{
    import std.file : remove, tempDir;
    import std.path : buildPath;
    import std.uuid : randomUUID;
    import std.string : representation;

    auto original = buildPath(tempDir(), randomUUID().toString ~ ".zip");
    auto edited = original ~ ".new";
    auto writer = createZip(original, "note".representation);
    scope(exit) remove(original);
    scope(exit) writer.abort();
    writer.add("same", "first".representation, ZipMethod.store);
    writer.add("same", "second".representation);
    writer.commit();

    replaceMember(original, edited, 1, ["n".representation, "ew".representation]);
    scope(exit) remove(edited);
    auto result = openZip(edited);
    scope(exit) result.close();
    assert(result.comment == "note".representation);
    auto matches = result.findAll("same");
    assert(matches.length == 2);
    assert(result.readAll(matches[0]) == "first".representation);
    assert(result.readAll(matches[1]) == "new".representation);
}
