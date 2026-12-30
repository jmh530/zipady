# The generator pipes stdout to a file so .NET must use data descriptors.
$ErrorActionPreference = 'Stop'
$outputStream = [Console]::OpenStandardOutput()
if ($outputStream.CanSeek) { throw 'Expected a pipe' }
$archive = [System.IO.Compression.ZipArchive]::new(
    $outputStream, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($name in $args) {
        $entry = $archive.CreateEntry($name)
        $entry.LastWriteTime = [DateTimeOffset]::new(2000, 1, 1, 12, 0, 0, [TimeSpan]::Zero)
        if ($name.EndsWith('/')) { continue }
        $stream = $entry.Open()
        try {
            $stream.Write([System.IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $name).Path))
        } finally {
            $stream.Dispose()
        }
    }
} finally {
    $archive.Dispose()
}
