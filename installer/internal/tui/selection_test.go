package tui

import (
	"strings"
	"testing"

	tea "github.com/charmbracelet/bubbletea"

	"github.com/aogallo/dotfiles/installer/internal/installer"
)

func TestModuleSelectionSupportsMultipleModules(t *testing.T) {
	model := NewModel()
	model.initializeModuleSelection(installer.FlowInstall)
	model.screen = ScreenModuleList

	model.cursor = 0
	updated, _ := model.Update(runeKey(' '))
	model = updated.(Model)
	model.cursor = 2
	updated, _ = model.Update(runeKey(' '))
	model = updated.(Model)

	got := model.selectedModuleIDs()
	// cursor 0 => nvim (deselected), cursor 2 => ghostty (deselected); zsh,browsers,tmux,git,lazygit,keyboard remain.
	want := []installer.ModuleID{installer.ModuleZsh, installer.ModuleBrowsers, installer.ModuleTmux, installer.ModuleGit, installer.ModuleLazygit, installer.ModuleKeyboard}
	if len(got) != len(want) {
		t.Fatalf("selected modules = %#v, want %#v", got, want)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Fatalf("selected modules = %#v, want %#v", got, want)
		}
	}
}

func TestModuleSelectionCanSelectAllAndNone(t *testing.T) {
	model := NewModel()
	model.initializeModuleSelection(installer.FlowInstall)
	model.screen = ScreenModuleList

	updated, _ := model.Update(runeKey('n'))
	model = updated.(Model)
	if got := model.selectedModuleCount(); got != 0 {
		t.Fatalf("selected count after n = %d, want 0", got)
	}

	updated, _ = model.Update(runeKey('a'))
	model = updated.(Model)
	if got, want := model.selectedModuleCount(), len(model.modules); got != want {
		t.Fatalf("selected count after a = %d, want %d", got, want)
	}
}

func TestModuleSelectionRejectsEmptySelection(t *testing.T) {
	model := NewModel()
	model.initializeModuleSelection(installer.FlowInstall)
	model.screen = ScreenModuleList
	model.setAllModulesSelected(false)

	updated, cmd := model.Update(key(tea.KeyEnter))
	got := updated.(Model)
	if got.Screen() != ScreenModuleList {
		t.Fatalf("screen = %q, want module list", got.Screen())
	}
	if got.selectionError == "" {
		t.Fatal("expected empty-selection validation message")
	}
	if cmd != nil {
		t.Fatal("empty selection must not schedule any command")
	}
}

func TestModuleSelectionViewShowsCheckboxesAndInstructions(t *testing.T) {
	model := NewModel()
	model.initializeModuleSelection(installer.FlowInstall)
	model.screen = ScreenModuleList
	view := model.View()
	for _, want := range []string{"[x]", "Selected:", "Space toggle", "select all", "select none"} {
		if !strings.Contains(view, want) {
			t.Fatalf("module selection view missing %q:\n%s", want, view)
		}
	}
}
