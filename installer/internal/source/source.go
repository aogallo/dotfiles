package source

import (
	"archive/tar"
	"compress/gzip"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

const (
	repository    = "aogallo/dotfiles"
	archivePrefix = "dotfiles-runtime-"
)

var httpClient = &http.Client{Timeout: 2 * time.Minute}

// Resolve returns a local repository during development or downloads the
// checksum-pinned runtime bundle for a released installer.
func Resolve(version, expectedSHA256 string) (string, error) {
	if version == "" || version == "dev" {
		if root := findRepositoryRoot(); root != "" {
			return root, nil
		}
		return "", errors.New("development runtime not found; run from a dotfiles checkout")
	}
	if len(expectedSHA256) != sha256.Size*2 {
		return "", errors.New("release does not contain a valid runtime SHA-256")
	}

	cacheBase, err := os.UserCacheDir()
	if err != nil {
		return "", fmt.Errorf("resolve user cache directory: %w", err)
	}
	cacheDir := filepath.Join(cacheBase, "dotfiles-installer", version)
	if validRuntime(cacheDir) {
		return cacheDir, nil
	}

	assetName := archivePrefix + version + ".tar.gz"
	assetURL := fmt.Sprintf("https://github.com/%s/releases/download/%s/%s", repository, version, assetName)
	request, err := http.NewRequest(http.MethodGet, assetURL, nil)
	if err != nil {
		return "", fmt.Errorf("create runtime download request: %w", err)
	}
	response, err := httpClient.Do(request)
	if err != nil {
		return "", fmt.Errorf("download runtime bundle: %w", err)
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return "", fmt.Errorf("download runtime bundle: GitHub returned %s", response.Status)
	}

	tempRoot, err := os.MkdirTemp(filepath.Dir(cacheDir), version+".tmp-*")
	if err != nil {
		if err := os.MkdirAll(filepath.Dir(cacheDir), 0o755); err != nil {
			return "", fmt.Errorf("create runtime cache: %w", err)
		}
		tempRoot, err = os.MkdirTemp(filepath.Dir(cacheDir), version+".tmp-*")
		if err != nil {
			return "", fmt.Errorf("create temporary runtime directory: %w", err)
		}
	}
	defer os.RemoveAll(tempRoot)

	archivePath := filepath.Join(tempRoot, "runtime.tar.gz")
	archiveFile, err := os.OpenFile(archivePath, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o600)
	if err != nil {
		return "", fmt.Errorf("create runtime archive: %w", err)
	}
	hash := sha256.New()
	_, copyErr := io.Copy(io.MultiWriter(archiveFile, hash), response.Body)
	closeErr := archiveFile.Close()
	if copyErr != nil {
		return "", fmt.Errorf("download runtime archive: %w", copyErr)
	}
	if closeErr != nil {
		return "", fmt.Errorf("close runtime archive: %w", closeErr)
	}
	actualSHA256 := hex.EncodeToString(hash.Sum(nil))
	if !strings.EqualFold(actualSHA256, expectedSHA256) {
		return "", fmt.Errorf("runtime archive checksum mismatch: got %s", actualSHA256)
	}

	extractRoot := filepath.Join(tempRoot, "runtime")
	if err := os.MkdirAll(extractRoot, 0o755); err != nil {
		return "", fmt.Errorf("create runtime extraction directory: %w", err)
	}
	if err := extractArchive(archivePath, extractRoot); err != nil {
		return "", err
	}
	if !validRuntime(extractRoot) {
		return "", errors.New("runtime bundle is incomplete: expected nvim, zsh, ghostty, browsers, Tmux, keyboard, and setup")
	}

	if err := os.RemoveAll(cacheDir); err != nil {
		return "", fmt.Errorf("replace stale runtime cache: %w", err)
	}
	if err := os.Rename(extractRoot, cacheDir); err != nil {
		if validRuntime(cacheDir) {
			return cacheDir, nil
		}
		return "", fmt.Errorf("activate runtime cache: %w", err)
	}
	return cacheDir, nil
}

func findRepositoryRoot() string {
	workingDir, err := os.Getwd()
	if err != nil {
		return ""
	}
	for dir := workingDir; ; dir = filepath.Dir(dir) {
		if validRuntime(dir) {
			return dir
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return ""
		}
	}
}

func validRuntime(root string) bool {
	for _, path := range []string{
		"nvim/dependencies.tsv",
		"zsh/dependencies.tsv",
		"ghostty/dependencies.tsv",
		"browsers/dependencies.tsv",
		"Tmux/dependencies.tsv",
		"git/gitconfig",
		"lazygit/config.yml",
		"keyboard/iris_rev__5.json",
		"setup",
	} {
		info, err := os.Stat(filepath.Join(root, path))
		if err != nil {
			return false
		}
		if path == "setup" && !info.IsDir() {
			return false
		}
	}
	return true
}

func extractArchive(archivePath, destination string) error {
	file, err := os.Open(archivePath)
	if err != nil {
		return fmt.Errorf("open runtime archive: %w", err)
	}
	defer file.Close()

	gz, err := gzip.NewReader(file)
	if err != nil {
		return fmt.Errorf("read runtime archive: %w", err)
	}
	defer gz.Close()

	reader := tar.NewReader(gz)
	for {
		header, err := reader.Next()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			return fmt.Errorf("read runtime archive entry: %w", err)
		}
		if header.Typeflag != tar.TypeDir && header.Typeflag != tar.TypeReg && header.Typeflag != tar.TypeRegA {
			return fmt.Errorf("unsupported runtime archive entry type for %q", header.Name)
		}

		clean := filepath.Clean(filepath.FromSlash(header.Name))
		if clean == "." || filepath.IsAbs(clean) || clean == ".." || strings.HasPrefix(clean, ".."+string(filepath.Separator)) {
			return fmt.Errorf("unsafe runtime archive path %q", header.Name)
		}
		target := filepath.Join(destination, clean)
		relative, err := filepath.Rel(destination, target)
		if err != nil || relative == ".." || strings.HasPrefix(relative, ".."+string(filepath.Separator)) {
			return fmt.Errorf("runtime archive path escapes destination: %q", header.Name)
		}

		if header.Typeflag == tar.TypeDir {
			if err := os.MkdirAll(target, 0o755); err != nil {
				return fmt.Errorf("create runtime directory %q: %w", header.Name, err)
			}
			continue
		}
		if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
			return fmt.Errorf("create parent for runtime file %q: %w", header.Name, err)
		}
		mode := os.FileMode(header.Mode) & 0o755
		if mode == 0 {
			mode = 0o644
		}
		output, err := os.OpenFile(target, os.O_CREATE|os.O_EXCL|os.O_WRONLY, mode)
		if err != nil {
			return fmt.Errorf("create runtime file %q: %w", header.Name, err)
		}
		_, copyErr := io.Copy(output, reader)
		closeErr := output.Close()
		if copyErr != nil {
			return fmt.Errorf("extract runtime file %q: %w", header.Name, copyErr)
		}
		if closeErr != nil {
			return fmt.Errorf("close runtime file %q: %w", header.Name, closeErr)
		}
	}
	return nil
}
