/++
Read selected members from a local ZIP or ZIP64 file.

Open a file with `openZip` and optional `ZipOptions`. Use `requireOne` for
a unique name or `findAll` for duplicates. Entries belong to that archive.

`readAll` and `readAllInto` verify the entire member. With `openEntry`,
read into a nonempty buffer until a successful zero count or call
`verifyRemaining` before relying on the output. `openCompressed` exposes
the raw payload without verifying the content.

Close cursors and then the archive. Closing a cursor early skips unread
data and any pending checks. Keep the file unchanged while open.
+/
module zipio;

public import zipio.reader;
public import zipio.types;
public import zipio.cursor;
