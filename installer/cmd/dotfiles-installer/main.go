package main

import (
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strings"

	tea "github.com/charmbracelet/bubbletea"

	"github.com/aogallo/dotfiles/installer/internal/source"
	"github.com/aogallo/dotfiles/installer/internal/tui"
)

var version = "dev"
var runtimeArchiveSHA256 = ""

func main() {
	os.Exit(run())
}

func run() int {
	return runWithOptions(os.Stdin, os.Stdout, os.Stderr, os.Args)
}

func runWithOptions(stdin, stdout, stderr *os.File, args []string) int {
	if err := validatePlatform(); err != nil {
		printStartupGuidance(
			stderr,
			args,
			"This release artifact cannot run on the current platform.",
			err.Error(),
		)
		return 1
	}
	if !isTerminal(stdin) || !isTerminal(stdout) {
		printStartupGuidance(
			stderr,
			args,
			"The installer must be run from a terminal so it can show prompts and keyboard guidance.",
			"Open a terminal, cd to the download location, then run the command below.",
		)
		return 1
	}

	runtimeRoot, err := source.Resolve(version, runtimeArchiveSHA256)
	if err != nil {
		printStartupGuidance(
			stderr,
			args,
			"The installer could not prepare its configuration resources.",
			err.Error(),
		)
		return 1
	}

	program := tea.NewProgram(
		tui.NewModelWithRoot(runtimeRoot),
		tea.WithInput(stdin),
		tea.WithOutput(stdout),
		tea.WithAltScreen(),
		tea.WithMouseCellMotion(),
	)
	finalModel, err := program.Run()
	if err != nil {
		printStartupGuidance(
			stderr,
			args,
			"The interactive terminal UI failed to start.",
			err.Error(),
		)
		return 1
	}

	model, ok := finalModel.(tui.Model)
	if !ok {
		return 1
	}

	return model.ExitCode()
}

func validatePlatform() error {
	return validatePlatformValues(runtime.GOOS, runtime.GOARCH)
}

func validatePlatformValues(goos, goarch string) error {
	switch goos {
	case "darwin", "linux":
		// Supported operating systems.
	default:
		return fmt.Errorf(
			"unsupported operating system %q; supported operating systems are macOS and Linux",
			goos,
		)
	}

	switch goarch {
	case "arm64", "amd64":
		// Supported architectures.
	default:
		return fmt.Errorf(
			"unsupported architecture %q; supported architectures are arm64 and amd64",
			goarch,
		)
	}

	return nil
}

func isTerminal(file *os.File) bool {
	if file == nil {
		return false
	}
	info, err := file.Stat()
	if err != nil {
		return false
	}
	return info.Mode()&os.ModeCharDevice != 0
}

func printStartupGuidance(
	stderr *os.File,
	args []string,
	reason, details string,
) {
	if stderr == nil {
		stderr = os.Stderr
	}
	guidance := tui.NewStartupErrorModel(tui.StartupError{Reason: reason, Details: details, Command: launchCommand(args)}).
		View()
	fmt.Fprint(stderr, guidance)
}

func launchCommand(args []string) string {
	name := fmt.Sprintf("dotfiles-installer-%s-%s", runtime.GOOS, runtime.GOARCH)
	if len(args) > 0 && strings.TrimSpace(args[0]) != "" {
		name = args[0]
	}
	if filepath.IsAbs(name) {
		return shellQuote(name)
	}
	if strings.ContainsRune(name, filepath.Separator) {
		return shellQuote(name)
	}
	return "./" + shellQuote(name)
}

func shellQuote(value string) string {
	if value == "" {
		return "''"
	}
	if strings.ContainsAny(value, " \t\n'\"\\$!") || strings.ContainsRune(value, 96) {
		return "'" + strings.ReplaceAll(value, "'", "'\\''") + "'"
	}
	return value
}
