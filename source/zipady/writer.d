/// Create a single-disk archive or rewrite selected entries to a new file.
module zipady.writer;

import zipady.types;
import zipady.reader : ZipArchive;
import zipady.output : Output;
import zipady.records : Member, endRecords;
import std.algorithm.comparison : min;
import std.array : Appender, appender;
import std.bitmanip : littleEndianToNative;
import std.digest.crc : CRC32;
import etc.c.zlib : z_stream, deflateInit2, deflateEnd, deflate, Z_NO_FLUSH,
    Z_FINISH, Z_OK, Z_STREAM_END, Z_DEFAULT_STRATEGY, Z_DEFLATED;

@safe:

/// Compression for new contents.
enum ZipMethod : ushort
{
    store = 0, /// Store the original bytes.
    deflate = 8 /// Raw DEFLATE, the default.
}

/// Exclusively create a new file. Existing destinations, including source
/// aliases, fail with ZipStatus.io. Pass source.comment when rewriting.
ZipWriter createZip(string path, immutable(ubyte)[] comment = null)
{
    return new ZipWriter(path, comment);
}

// As for inflate, zlib retains the z_stream address but borrows the input
// and output slices only during a synchronous call.
private struct Deflater
{
    import core.stdc.stdlib : calloc, free;
    private z_stream* stream;
    @disable this(this);

    void start(int level) @trusted
    {
        stream = cast(z_stream*) calloc(1, z_stream.sizeof);
        if (!stream || deflateInit2(stream, level, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) != Z_OK)
        {
            free(stream);
            stream = null;
            throw new ZipException(ZipStatus.deflate, "Cannot initialize raw DEFLATE");
        }
    }

    bool step(scope const(ubyte)[] input, scope ubyte[] output, bool finish,
        out size_t used, out size_t made) @trusted
    {
        stream.next_in = input.ptr;
        stream.avail_in = cast(uint) input.length;
        stream.next_out = output.ptr;
        stream.avail_out = cast(uint) output.length;
        auto rc = deflate(stream, finish ? Z_FINISH : Z_NO_FLUSH);
        used = input.length - stream.avail_in;
        made = output.length - stream.avail_out;
        stream.next_in = null;
        stream.next_out = null;
        if (finish && rc == Z_STREAM_END) return true;
        check(rc == Z_OK && (used || made), "Raw DEFLATE failed", ZipStatus.deflate);
        return false;
    }

    bool release() @trusted nothrow @nogc
    {
        if (!stream) return true;
        auto rc = deflateEnd(stream);
        free(stream);
        stream = null;
        return rc == Z_OK;
    }
}

/// One active member per writer. Use on one thread. Any failed operation
/// closes the writer. Only commit writes the directory and end records.
/// Use scope(exit) writer.abort() to release resources on early returns.
final class ZipWriter
{
    private
    {
        Output file;
        immutable(ubyte)[] comment;
        Appender!(ubyte[]) directory;
        size_t count;
        bool active;
        Member member;
        ulong payload;
        Deflater encoder;
        CRC32 crc;
        ubyte[] buffer;
    }

    private this(string path, immutable(ubyte)[] comment)
    {
        check(comment.length <= ushort.max, "Archive comment too long", ZipStatus.limit);
        this.comment = comment;
        directory = appender!(ubyte[]);
        buffer = new ubyte[64 * 1024];
        file.create(path);
    }

    ~this() { release(); }

    private bool release() nothrow @nogc
    {
        encoder.release();
        directory = directory.init;
        member = Member.init;
        comment = null;
        buffer = null;
        return file.release();
    }

    private void requireState(bool writing) const
    {
        check(!file.closed, "Closed ZIP writer", ZipStatus.closed);
        check(active == writing, writing ? "No open ZIP entry" : "Finish the current ZIP entry first");
    }

    /// Add a complete entry. The data may be reused immediately.
    void add(string name, scope const(ubyte)[] data, ZipMethod method = ZipMethod.deflate, int level = -1)
    {
        beginEntry(name, method, level);
        write(data);
        finishEntry();
    }

    /// Start a member with a UTF-8 name. DEFLATE levels are -1 (zlib
    /// default) or 0 through 9. Store takes only the default level.
    void beginEntry(string name, ZipMethod method = ZipMethod.deflate, int level = -1)
    {
        import std.utf : validate;
        import core.exception : UnicodeException;
        import std.algorithm.searching : canFind;
        scope(failure) release();
        requireState(false);
        auto raw = cast(immutable(ubyte)[]) name;
        check(raw.length <= ushort.max, "Name too long", ZipStatus.limit);
        check(raw.length && !raw.canFind(ubyte(0)), "Empty name or NUL in ZIP name");
        try validate(name);
        catch (UnicodeException) throw new ZipException(ZipStatus.invalid, "Invalid UTF-8 name");
        member = Member.init;
        member.header.rawName = raw;
        member.header.flags = 0x800;
        member.header.modDate = member.localDate = 0x21; // 1980-01-01
        start(method, level);
    }

    /// Start new contents with the source member's name, method and
    /// transferable metadata. Does not read or verify the old payload.
    void beginReplacement(ZipArchive source, const ZipEntry entry, int level = -1)
    {
        scope(failure) release();
        requireState(false);
        check(source !is null, "Missing source archive");
        member = Member.init;
        member.inheritMetadata(entry, source.local(entry), true);
        member.header.flags &= ~6; // old DEFLATE tuning bits
        start(cast(ZipMethod) entry.method, level);
    }

    private void start(ZipMethod method, int level)
    {
        check(method == ZipMethod.store || method == ZipMethod.deflate,
            "Unsupported ZIP compression method", ZipStatus.unsupported);
        check(level == -1 || (method == ZipMethod.deflate && level >= 0 && level <= 9),
            "Invalid compression level");
        if (method == ZipMethod.deflate) encoder.start(level);
        crc = CRC32.init;
        member.header.method = method;
        member.header.crc32 = 0;
        member.offset = file.tell;
        file.put(member.localHeader(true));
        payload = file.tell;
        active = true;
    }

    /// Consume a borrowed chunk synchronously. Empty writes are allowed.
    void write(scope const(ubyte)[] data)
    {
        scope(failure) release();
        requireState(true);
        check(data.length <= ulong.max - member.expanded, "ZIP entry too large", ZipStatus.limit);
        member.expanded += data.length;
        while (data.length)
        {
            auto chunk = data[0 .. min(data.length, uint.max)];
            crc.put(chunk);
            if (member.header.method == ZipMethod.store) file.put(chunk);
            else pump(chunk, false);
            data = data[chunk.length .. $];
        }
    }

    private void pump(scope const(ubyte)[] input, bool finish)
    {
        while (input.length || finish)
        {
            size_t used, made;
            bool ended = encoder.step(input, buffer, finish, used, made);
            file.put(buffer[0 .. made]);
            if (ended) break;
            input = input[used .. $];
        }
    }

    /// Finish compression, patch the local header and remember the directory record.
    void finishEntry()
    {
        scope(failure) release();
        requireState(true);
        if (member.header.method == ZipMethod.deflate)
        {
            pump(null, true);
            check(encoder.release(), "Cannot finish raw DEFLATE", ZipStatus.deflate);
        }
        auto end = file.tell;
        member.compressed = end - payload;
        member.header.crc32 = littleEndianToNative!uint(crc.finish());
        file.seek(member.offset);
        file.put(member.localHeader(true));
        file.seek(end);
        record();
    }

    private void record()
    {
        member.encode(directory, true);
        ++count;
        member = Member.init;
        active = false;
    }

    /// Copy one compressed payload exactly, trusting the source sizes and CRC.
    /// To verify first, call verifyRemaining on a decoded cursor and close it.
    void copyCompressed(ZipArchive source, const ZipEntry entry)
    {
        scope(failure) release();
        requireState(false);
        check(source !is null, "Missing source archive");
        ZipLocal local;
        auto raw = source.openCompressedWithLocal(entry, local);
        scope(exit) raw.close();
        member.inheritMetadata(entry, local, false);
        member.offset = file.tell;
        file.put(member.localHeader(false));
        while (true)
        {
            auto n = raw.readInto(buffer);
            if (!n) break;
            file.put(buffer[0 .. n]);
        }
        record();
    }

    /// Write the directory, end records and comment, then check close.
    /// A failed commit leaves an output file that must be discarded.
    void commit()
    {
        scope(failure) release();
        requireState(false);
        auto start = file.tell;
        file.put(directory.data);
        file.put(endRecords(start, file.tell - start, count, comment));
        check(release(), "Cannot close ZIP output", ZipStatus.io);
    }

    /// Close without committing. Idempotent. Leaves the file in place.
    void abort()
    {
        check(release(), "Cannot close ZIP output", ZipStatus.io);
    }
}

unittest
{
    import std.file : remove, tempDir;
    import std.path : buildPath;
    import std.uuid : randomUUID;
    import std.exception : assertThrown;
    foreach (failure; ["seek", "write", "close"])
    {
        auto path = buildPath(tempDir(), randomUUID().toString ~ ".zip");
        auto writer = createZip(path);
        scope(exit) remove(path);
        scope(exit) writer.abort();
        writer.beginEntry("data");
        if (failure != "seek") writer.finishEntry();
        writer.file.failAt = failure;
        try
        {
            if (failure == "seek") writer.finishEntry();
            else writer.commit();
            assert(false);
        }
        catch (ZipException e) { assert(e.status == ZipStatus.io); }
        assert(writer.file.closed);
        assert(writer.member.header.rawName is null && writer.buffer is null);
        assertThrown!ZipException(writer.commit());
    }
}
