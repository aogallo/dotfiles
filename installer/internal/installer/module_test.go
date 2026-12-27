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
		{ModuleTmux, "tmux", AutomationManualOnly, "", "Tmux/README.md"},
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


func contains(values []string, want string) bool {
	for _, value := range values {
		if value == want {
			return true
		}
	}
	return false
}
