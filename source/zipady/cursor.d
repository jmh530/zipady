/// Read decoded or compressed bytes from one entry at a time.
/// Open separate cursors to alternate reads. Copying a cursor reference
/// shares its current position.
module zipady.cursor;

import zipady.file;
import zipady.types;
import std.algorithm.comparison : min;
import std.bitmanip : littleEndianToNative;
import std.digest.crc : CRC32;
import etc.c.zlib : z_stream, inflateInit2, inflateEnd, inflate, Z_NO_FLUSH,
    Z_OK, Z_STREAM_END;

@safe:

private struct Payload
{
    Source file;
    ulong pos, remaining;
    ZipStatus status;

    ZipStatus ready() nothrow @nogc
    {
        if (file is null || file.closed) return ZipStatus.closed;
        return status;
    }

    ZipStatus take(scope ubyte[] dst, out size_t n) nothrow @nogc
    {
        auto toRead = min(remaining, dst.length);
        if (toRead && !file.readAt(pos, dst[0 .. toRead]))
            return status = ZipStatus.io;
        n = toRead;
        pos += n;
        remaining -= n;
        return ZipStatus.ok;
    }
}

private void report(ZipStatus s)
{
    import std.conv : to;
    if (s != ZipStatus.ok) throw new ZipException(s, "ZIP read failed (" ~ s.to!string ~ ")");
}

/// Read only the payload, excluding the local header and any descriptor.
/// Reaching the end of the payload does not verify the decoded data or CRC.
final class CompressedCursor
{
    private Payload data;
    package this(Source file, const ZipEntry e, ZipLocal info)
    {
        data = Payload(file, info.payloadOffset, e.compressedSize);
    }

    /// Read up to dst.length payload bytes. On error n is zero and dst must be discarded.
    ZipStatus tryReadInto(scope ubyte[] dst, out size_t n) nothrow @nogc
    {
        auto s = data.ready();
        return s == ZipStatus.ok ? data.take(dst, n) : s;
    }

    /// Return the payload byte count or throw ZipException. An empty request consumes nothing.
    size_t readInto(scope ubyte[] dst)
    {
        size_t n;
        report(tryReadInto(dst, n));
        return n;
    }

    /// Stop reading without draining. Idempotent.
    void close() nothrow @nogc { data.file = null; }
}

/// zlib retains a back-pointer to z_stream. Keep it off the D stack and GC heap.
/// The only borrowed pointers are installed for the duration of one inflate call.
private struct Inflater
{
    import core.stdc.stdlib : calloc, free;
    private z_stream* stream;
    @disable this(this);

    void start() @trusted
    {
        stream = cast(z_stream*) calloc(1, z_stream.sizeof);
        if (!stream || inflateInit2(stream, -15) != Z_OK)
        {
            free(stream);
            stream = null;
            throw new ZipException(ZipStatus.deflate, "Cannot initialize raw inflate");
        }
    }

    int step(scope const(ubyte)[] input, scope ubyte[] output,
        out size_t consumed, out size_t made) @trusted nothrow @nogc
    {
        stream.next_in = input.ptr;
        stream.avail_in = cast(uint) input.length;
        stream.next_out = output.ptr;
        stream.avail_out = cast(uint) output.length;
        auto result = inflate(stream, Z_NO_FLUSH);
        consumed = input.length - stream.avail_in;
        made = output.length - stream.avail_out;
        stream.next_in = null;
        stream.next_out = null;
        return result;
    }

    void release() @trusted nothrow @nogc
    {
        if (stream)
        {
            inflateEnd(stream);
            free(stream);
            stream = null;
        }
    }
}

/// Read the contents of a stored or DEFLATE entry.
/// The last block can arrive before the CRC check. Wait for `verified`
/// before relying on the data.
final class EntryCursor
{
    private
    {
        Payload data;
        Inflater decoder;
        ubyte[] buffer, pending;
        ulong remaining;
        CRC32 crc;
        uint expected;
        bool deflated, ended, complete;
    }

    package this(Source file, const ZipEntry e, ZipLocal info)
    {
        data = Payload(file, info.payloadOffset, e.compressedSize);
        remaining = e.uncompressedSize;
        expected = e.crc32;
        deflated = e.method == 8;
        if (deflated)
        {
            buffer = new ubyte[64 * 1024];
            decoder.start();
        }
    }

    ~this() { decoder.release(); }

    /// True only after size, DEFLATE termination (if applicable) and CRC checks.
    @property bool verified() const nothrow @nogc { return complete; }

    /// Close without consuming or validating unread bytes. Idempotent.
    void close() nothrow @nogc
    {
        decoder.release();
        data.file = null;
        pending = buffer = null;
    }

    // Always called with nonempty output. zlib can have pending output or an
    // end marker after the last input byte. Require progress or stream end.
    private ZipStatus pump(scope ubyte[] dst, out size_t n) nothrow @nogc
    {
        while (!ended)
        {
            if (!pending.length && data.remaining)
            {
                size_t got;
                auto s = data.take(buffer, got);
                if (s != ZipStatus.ok) return s;
                pending = buffer[0 .. got];
            }
            size_t used;
            int rc = decoder.step(pending, dst, used, n);
            pending = pending[used .. $];
            ended = rc == Z_STREAM_END;
            if (!ended && (rc != Z_OK || (!used && !n))) return ZipStatus.deflate;
            if (n) break;
        }
        return ZipStatus.ok;
    }

    private ZipStatus finish() nothrow @nogc
    {
        if (deflated && !ended)
        {
            ubyte[1] probe;
            size_t n;
            auto s = pump(probe[], n);
            if (s != ZipStatus.ok) return s;
            if (n || !ended) return ZipStatus.sizeMismatch;
        }
        if (pending.length || data.remaining) return ZipStatus.sizeMismatch;
        if (littleEndianToNative!uint(crc.finish()) != expected) return ZipStatus.crcMismatch;
        complete = true;
        return ZipStatus.ok;
    }

    /// Read into `dst` without allocating on the D garbage-collected heap.
    /// Check the returned status first. On failure `n` is zero and you
    /// should discard all output from this cursor. On success with a
    /// nonempty buffer, `n == 0` means verification passed.
    ZipStatus tryReadInto(scope ubyte[] dst, out size_t n) nothrow @nogc
    {
        auto ready = data.ready();
        if (ready != ZipStatus.ok || !dst.length || complete) return ready;
        if (!remaining) return data.status = finish();

        auto chunk = dst[0 .. min(remaining, dst.length, uint.max)];
        size_t made;
        auto s = deflated ? pump(chunk, made) : data.take(chunk, made);
        if (s != ZipStatus.ok) return data.status = s;
        if (!made) return data.status = ZipStatus.sizeMismatch;
        crc.put(chunk[0 .. made]);
        remaining -= made;
        n = made;
        return ZipStatus.ok;
    }

    /// Return the number of decoded bytes written to `dst`, or throw `ZipException`.
    /// A short read can occur before the end. An empty buffer consumes nothing.
    size_t readInto(scope ubyte[] dst)
    {
        size_t n;
        report(tryReadInto(dst, n));
        return n;
    }

    /// Discard any unread bytes and verify the stream, sizes and CRC.
    void verifyRemaining()
    {
        ubyte[16 * 1024] scratch = void;
        while (readInto(scratch[])) {}
    }
}
