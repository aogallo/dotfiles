package source

import (
	"archive/tar"
	"compress/gzip"
	"crypto/sha256"
	"encoding/hex"
	"os"
	"path/filepath"
	"testing"
)

func TestFindRepositoryRoot(t *testing.T) {
	root := t.TempDir()
	for _, path := range []string{"nvim/dependencies.tsv", "zsh/dependencies.tsv", "ghostty/dependencies.tsv", "browsers/dependencies.tsv", "Tmux/dependencies.tsv", "git/gitconfig", "lazygit/config.yml", "keyboard/iris_rev__5.json", "setup"} {
		fullPath := filepath.Join(root, path)
		if path == "setup" {
			if err := os.MkdirAll(fullPath, 0o755); err != nil {
				t.Fatal(err)
			}
		} else {
			if err := os.MkdirAll(filepath.Dir(fullPath), 0o755); err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(fullPath, []byte("# test\n"), 0o644); err != nil {
				t.Fatal(err)
			}
		}
	}
	old, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	if err := os.Chdir(root); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chdir(old) })
	want, err := filepath.EvalSymlinks(root)
	if err != nil {
		t.Fatal(err)
	}
	if got := findRepositoryRoot(); got != want {
		t.Fatalf("root = %q, want %q", got, want)
	}
}

func TestExtractArchiveRejectsTraversal(t *testing.T) {
	archivePath := filepath.Join(t.TempDir(), "unsafe.tar.gz")
	file, err := os.Create(archivePath)
	if err != nil {
		t.Fatal(err)
	}
	gz := gzip.NewWriter(file)
	tw := tar.NewWriter(gz)
	if err := tw.WriteHeader(&tar.Header{Name: "../outside", Mode: 0o644, Size: 1, Typeflag: tar.TypeReg}); err != nil {
		t.Fatal(err)
	}
	if _, err := tw.Write([]byte("x")); err != nil {
		t.Fatal(err)
	}
	if err := tw.Close(); err != nil {
		t.Fatal(err)
	}
	if err := gz.Close(); err != nil {
		t.Fatal(err)
	}
	if err := file.Close(); err != nil {
		t.Fatal(err)
	}

	if err := extractArchive(archivePath, t.TempDir()); err == nil {
		t.Fatal("expected traversal to be rejected")
	}
}

func TestRuntimeChecksumFormat(t *testing.T) {
	sum := sha256.Sum256([]byte("runtime"))
	if got := hex.EncodeToString(sum[:]); len(got) != sha256.Size*2 {
		t.Fatalf("checksum length = %d", len(got))
	}
}
