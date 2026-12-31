// Stream a Go archive/zip sample with descriptors for both Store and DEFLATE.
package main

import (
	"archive/zip"
	"log"
	"os"
	"strings"
	"time"
)

func main() {
	out := zip.NewWriter(os.Stdout)
	for _, name := range os.Args[1:] {
		header := zip.FileHeader{
			Name:     name,
			Method:   zip.Deflate,
			Modified: time.Date(2000, 1, 1, 12, 0, 0, 0, time.UTC),
		}
		if name == "binary" {
			header.Method = zip.Store
		}
		entry, err := out.CreateHeader(&header)
		if err != nil {
			log.Fatal(err)
		}
		if strings.HasSuffix(name, "/") {
			continue
		}
		data, err := os.ReadFile(name)
		if err != nil {
			log.Fatal(err)
		}
		if _, err := entry.Write(data); err != nil {
			log.Fatal(err)
		}
	}
	if err := out.Close(); err != nil {
		log.Fatal(err)
	}
}
