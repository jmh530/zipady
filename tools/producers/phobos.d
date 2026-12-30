/// Create the Phobos compatibility sample with ZIP64 end records.
module phobos;

import std.file : read, write;
import std.zip : ArchiveMember, CompressionMethod, ZipArchive;

void main(string[] args)
{
    auto archive = new ZipArchive;
    archive.isZip64 = true;
    foreach (name; args[1 .. $])
    {
        auto member = new ArchiveMember;
        member.name = name;
        member.flags = 1 << 11; // UTF-8
        member.compressionMethod = name == "data.txt"
            ? CompressionMethod.deflate : CompressionMethod.none;
        if (name[$ - 1] != '/') member.expandedData(cast(ubyte[]) read(name));
        archive.addMember(member);
    }
    write("phobos64.zip", archive.build());
}
