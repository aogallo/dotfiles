package main

import (
	"os"
	"strings"
	"testing"
)

func TestValidatePlatformValues(t *testing.T) {
	tests := []struct {
		name    string
		goos    string
		goarch  string
		wantErr bool
	}{
		{name: "macOS Apple Silicon", goos: "darwin", goarch: "arm64"},
		{name: "macOS Intel", goos: "darwin", goarch: "amd64"},
		{name: "Linux ARM64", goos: "linux", goarch: "arm64"},
		{name: "Linux x86_64", goos: "linux", goarch: "amd64"},
		{name: "Windows is not supported yet", goos: "windows", goarch: "amd64", wantErr: true},
		{name: "unsupported architecture", goos: "linux", goarch: "386", wantErr: true},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := validatePlatformValues(tt.goos, tt.goarch)
			if tt.wantErr && err == nil {
				t.Fatal("validatePlatformValues() error = nil, want error")
			}
			if !tt.wantErr && err != nil {
				t.Fatalf("validatePlatformValues() error = %v, want nil", err)
			}
		})
	}
}

func TestRunWithOptionsRejectsNonInteractiveLaunch(t *testing.T) {
	stdin := tempFile(t, "stdin")
	stdout := tempFile(t, "stdout")
	stderr := tempFile(t, "stderr")

	exitCode := runWithOptions(stdin, stdout, stderr, []string{"/tmp/dotfiles-installer-darwin-arm64"})
	if exitCode != 1 {
		t.Fatalf("exit code = %d, want 1", exitCode)
	}
	if _, err := stderr.Seek(0, 0); err != nil {
		t.Fatalf("Seek(stderr) error = %v", err)
	}
	content, err := os.ReadFile(stderr.Name())
	if err != nil {
		t.Fatalf("ReadFile(stderr) error = %v", err)
	}
	for _, want := range []string{
		"must be run from a terminal",
		"/tmp/dotfiles-installer-darwin-arm64",
		"bootstrap --prefer-binary",
	} {
		if !strings.Contains(string(content), want) {
			t.Fatalf("stderr missing %q:\n%s", want, content)
		}
	}
}

func tempFile(t *testing.T, name string) *os.File {
	t.Helper()
	file, err := os.CreateTemp(t.TempDir(), name)
	if err != nil {
		t.Fatalf("CreateTemp(%s) error = %v", name, err)
	}
	t.Cleanup(func() { _ = file.Close() })
	return file
}
