import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDateTime;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

// Use the default DEFLATE method even for the directory and empty file.
class ZipSample {
    public static void main(String[] names) throws IOException {
        try (var out = new ZipOutputStream(new FileOutputStream(FileDescriptor.out))) {
            for (String name : names) {
                var entry = new ZipEntry(name);
                entry.setTimeLocal(LocalDateTime.of(2000, 1, 1, 12, 0));
                out.putNextEntry(entry);
                if (!entry.isDirectory()) {
                    Files.copy(Path.of(name), out);
                }
                out.closeEntry();
            }
        }
    }
}
