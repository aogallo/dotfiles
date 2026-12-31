package installer

import "testing"

func TestModuleMetadata(t *testing.T) {
	t.Parallel()

	tests := []struct {
		id           ModuleID
		wantName     string
		wantLevel    AutomationLevel
		wantManifest string
		wantSource   string
	}{
		{ModuleNeovim, "Neovim", AutomationConfirmationRequired, "nvim/dependencies.tsv", "setup/link-nvim-config.sh"},
		{ModuleZsh, "zsh", AutomationConfirmationRequired, "zsh/dependencies.tsv", "setup/link-zsh-config.sh"},
		{ModuleGhostty, "Ghostty", AutomationConfirmationRequired, "ghostty/dependencies.tsv", "setup/link-ghostty-config.sh"},
		{ModuleBrowsers, "Browsers", AutomationConfirmationRequired, "browsers/dependencies.tsv", "setup/validate-browsers.sh"},
		{ModuleTmux, "tmux", AutomationConfirmationRequired, "Tmux/dependencies.tsv", "setup/link-tmux-config.sh"},
		{ModuleGit, "git", AutomationConfirmationRequired, "", "setup/link-git-config.sh"},
		{ModuleLazygit, "lazygit", AutomationConfirmationRequired, "", "setup/link-lazygit-config.sh"},
		{ModuleKeyboard, "keyboard", AutomationManualOnly, "", "keyboard/iris_rev__5.json"},
	}

	for _, tt := range tests {
		tt := tt
		t.Run(string(tt.id), func(t *testing.T) {
			t.Parallel()

			module, ok := ModuleByID(tt.id)
			if !ok {
				t.Fatalf("ModuleByID(%q) ok = false, want true", tt.id)
			}
			if module.Name != tt.wantName {
				t.Fatalf("Name = %q, want %q", module.Name, tt.wantName)
			}
			if module.AutomationLevel != tt.wantLevel {
				t.Fatalf("AutomationLevel = %q, want %q", module.AutomationLevel, tt.wantLevel)
			}
			if module.DependencyManifest != tt.wantManifest {
				t.Fatalf("DependencyManifest = %q, want %q", module.DependencyManifest, tt.wantManifest)
			}
			if !contains(module.SourcePaths, tt.wantSource) {
				t.Fatalf("SourcePaths = %v, want to contain %q", module.SourcePaths, tt.wantSource)
			}
		})
	}
}

func TestDependencyCategoryBuckets(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name   string
		source string
		hint   string
		want   DependencyCategory
	}{
		{"mason", "mason", "MasonInstall gopls", DependencyCategoryMason},
		{"mason prefixed", "mason/nvim", "Mason package", DependencyCategoryMason},
		{"homebrew installable", "homebrew", "brew install gh", DependencyCategoryInstallable},
		{"go installable", "go", "go install gotest.tools/gotestsum@latest", DependencyCategoryInstallable},
		{"curl manual", "curl", "Use the installer at https://astral.sh/ty", DependencyCategoryManual},
		{"external manual", "external", "Install manually", DependencyCategoryManual},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			dep := Dependency{Source: tt.source, InstallHint: tt.hint}
			if got := dep.Category(); got != tt.want {
				t.Fatalf("Category() = %q, want %q", got, tt.want)
			}
		})
	}
}

func contains(values []string, want string) bool {
	for _, value := range values {
		if value == want {
			return true
		}
	}
	return false
}
