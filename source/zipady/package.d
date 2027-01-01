/++
Read and write entries in local ZIP and ZIP64 files.

Call $(LINK2 writer.html#createZip, createZip) to create a new file.
Add bytes with `add`, stream a member with `beginEntry`, `write` and
`finishEntry`, or use `copyCompressed` to transfer an existing payload.
Only `commit` completes the archive. Use `scope(exit)` to call `abort`.

Call $(LINK2 reader.html#openZip, openZip) with a path and optional
$(LINK2 types.html#ZipOptions, ZipOptions). If you expect exactly one
entry with a given name, use `requireOne`. If the name can occur more
than once, use `findAll` to get each match in directory order.

For a small entry, `readAll` returns the verified bytes in a new array.
Use `readAllInto` if you already have space for the whole entry.
For larger entries, call `openEntry` and reuse a buffer for each read.
With a nonempty buffer, a successful read of zero bytes means the
contents have passed verification. You can also call `verifyRemaining`
to discard the rest and finish the checks.

Use `openCompressed` to read the original compressed bytes. Raw reads
skip content verification.

Keep the file unchanged while it is open. Close each cursor before
closing the archive. Closing a cursor early skips any pending checks.

See_Also:
$(LINK2 writer.html#ZipWriter, Writing and rewriting) ·
$(LINK2 reader.html#ZipArchive, Archive operations) ·
$(LINK2 types.html#ZipEntry, Entry metadata) ·
$(LINK2 cursor.html#EntryCursor, Decoded reads) ·
$(LINK2 cursor.html#CompressedCursor, Raw reads) ·
$(LINK2 types.html#ZipStatus, Error codes)
+/
module zipady;

public import zipady.reader;
public import zipady.types;
public import zipady.cursor;
public import zipady.writer;
