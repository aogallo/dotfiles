package installer

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func TestActionClassificationSafety(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name    string
		action  Action
		wantErr bool
	}{
		{
			name: "manual-only action rejects command",
			action: Action{
				ID:             "keyboard-via-import",
				ModuleID:       ModuleKeyboard,
				Kind:           StepManualGuidance,
				Classification: ActionManualOnly,
				Command:        []string{"setup/validate-nvim-deps.sh"},
			},
			wantErr: true,
		},
		{
			name: "manual-only guidance without command is valid",
			action: Action{
				ID:             "keyboard-via-import",
				ModuleID:       ModuleKeyboard,
				Kind:           StepManualGuidance,
				Classification: ActionManualOnly,
			},
		},
		{
			name: "mutating step requires confirmation",
			action: Action{
				ID:             "nvim-link-apply",
				ModuleID:       ModuleNeovim,
				Kind:           StepLink,
				Classification: ActionAutomatic,
				Command:        []string{"setup/link-nvim-config.sh", "--apply"},
			},
			wantErr: true,
		},
		{
			name: "confirmed mutating step is valid",
			action: Action{
				ID:             "nvim-link-apply",
				ModuleID:       ModuleNeovim,
				Kind:           StepLink,
				Classification: ActionConfirmationRequired,
				Command:        []string{"setup/link-nvim-config.sh", "--apply"},
			},
		},
	}

	for _, tt := range tests {
		tt := tt
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			err := tt.action.Validate()
			if (err != nil) != tt.wantErr {
				t.Fatalf("Validate() error = %v, wantErr %v", err, tt.wantErr)
			}
		})
	}
}

func TestPlanBuilderRequiresPreviewBeforeMutation(t *testing.T) {
	t.Parallel()

	builder := NewPlanBuilder(FlowInstall)
	err := builder.AddStep(Action{
		ID:             "nvim-link-apply",
		ModuleID:       ModuleNeovim,
		Kind:           StepLink,
		Classification: ActionConfirmationRequired,
		Command:        []string{"setup/link-nvim-config.sh", "--apply"},
	})
	if err == nil {
		t.Fatal("AddStep() error = nil, want dry-run/report ordering error")
	}
}

func TestPlanBuilderAcceptsPreviewBeforeMutation(t *testing.T) {
	t.Parallel()

	builder := NewPlanBuilder(FlowInstall)
	if err := builder.AddStep(Action{
		ID:             "nvim-link-dry-run",
		ModuleID:       ModuleNeovim,
		Kind:           StepDryRun,
		Classification: ActionDryRunReportOnly,
		Command:        []string{"setup/link-nvim-config.sh", "--dry-run"},
	}); err != nil {
		t.Fatalf("AddStep(dry-run) error = %v", err)
	}

	if err := builder.AddStep(Action{
		ID:             "nvim-link-apply",
		ModuleID:       ModuleNeovim,
		Kind:           StepLink,
		Classification: ActionConfirmationRequired,
		Command:        []string{"setup/link-nvim-config.sh", "--apply"},
	}); err != nil {
		t.Fatalf("AddStep(apply) error = %v", err)
	}

	plan := builder.Build()
	if !plan.RequiresConfirmation {
		t.Fatal("Build().RequiresConfirmation = false, want true")
	}
}

func TestApprovedScriptArgvGeneration(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name string
		argv []string
	}{
		{"nvim validator", []string{"setup/validate-nvim-deps.sh"}},
		{"nvim preflight validator", []string{"setup/validate-nvim-deps.sh", "--preflight"}},
		{"nvim post-install validator", []string{"setup/validate-nvim-deps.sh", "--post-install"}},
		{"nvim bootstrap dry-run", []string{"setup/bootstrap-nvim-deps.sh", "--dry-run"}},
		{"nvim bootstrap install", []string{"setup/bootstrap-nvim-deps.sh", "--install"}},
		{"nvim link dry-run", []string{"setup/link-nvim-config.sh", "--dry-run"}},
		{"nvim link apply", []string{"setup/link-nvim-config.sh", "--apply"}},
		{"nvim link apply backup", []string{"setup/link-nvim-config.sh", "--apply", "--backup"}},
		{"nvim link remove", []string{"setup/link-nvim-config.sh", "--apply", "--remove"}},
		{"zsh validator", []string{"setup/validate-zsh-config.sh"}},
		{"zsh bootstrap dry-run", []string{"setup/bootstrap-zsh-deps.sh", "--dry-run"}},
		{"zsh bootstrap install", []string{"setup/bootstrap-zsh-deps.sh", "--install"}},
		{"ghostty validator", []string{"setup/validate-ghostty-config.sh"}},
		{"ghostty bootstrap dry-run", []string{"setup/bootstrap-ghostty-deps.sh", "--dry-run"}},
		{"ghostty bootstrap install", []string{"setup/bootstrap-ghostty-deps.sh", "--install"}},
		{"browsers validator", []string{"setup/validate-browsers.sh"}},
		{"browsers bootstrap dry-run", []string{"setup/bootstrap-browsers-deps.sh", "--dry-run"}},
		{"browsers bootstrap install", []string{"setup/bootstrap-browsers-deps.sh", "--install"}},
		{"ghostty link dry-run", []string{"setup/link-ghostty-config.sh", "--dry-run"}},
		{"ghostty link apply", []string{"setup/link-ghostty-config.sh", "--apply"}},
		{"ghostty link apply backup", []string{"setup/link-ghostty-config.sh", "--apply", "--backup"}},
		{"ghostty link remove", []string{"setup/link-ghostty-config.sh", "--remove"}},
		{"tmux validator", []string{"setup/validate-tmux-config.sh"}},
		{"tmux bootstrap dry-run", []string{"setup/bootstrap-tmux-deps.sh", "--dry-run"}},
		{"tmux bootstrap install", []string{"setup/bootstrap-tmux-deps.sh", "--install"}},
		{"tmux link dry-run", []string{"setup/link-tmux-config.sh", "--dry-run"}},
		{"tmux link apply backup", []string{"setup/link-tmux-config.sh", "--apply", "--backup"}},
		{"tmux link remove", []string{"setup/link-tmux-config.sh", "--remove"}},
		{"editor resolver", []string{"setup/resolve-editor.sh"}},
		{"git validator", []string{"setup/validate-git-config.sh"}},
		{"git link dry-run", []string{"setup/link-git-config.sh", "--dry-run"}},
		{"git link apply backup", []string{"setup/link-git-config.sh", "--apply", "--backup"}},
		{"git link remove", []string{"setup/link-git-config.sh", "--remove"}},
		{"lazygit validator", []string{"setup/validate-lazygit-config.sh"}},
		{"lazygit link dry-run", []string{"setup/link-lazygit-config.sh", "--dry-run"}},
		{"lazygit link apply backup", []string{"setup/link-lazygit-config.sh", "--apply", "--backup"}},
		{"lazygit link remove", []string{"setup/link-lazygit-config.sh", "--remove"}},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			got, err := NewApprovedCommand(tt.argv[0], tt.argv[1:]...)
			if err != nil {
				t.Fatalf("NewApprovedCommand() error = %v", err)
			}
			if !reflect.DeepEqual(got, tt.argv) {
				t.Fatalf("NewApprovedCommand() = %#v, want %#v", got, tt.argv)
			}
		})
	}
}

func TestApprovedScriptArgvRejectsMacOSScript(t *testing.T) {
	t.Parallel()

	if _, err := NewApprovedCommand("setup/removed-script.sh"); err == nil {
		t.Fatal("NewApprovedCommand(setup/removed-script.sh) error = nil, want rejection")
	}
}

func TestApprovedScriptsAreExecutable(t *testing.T) {
	t.Parallel()

	root := filepath.Clean(filepath.Join("..", "..", ".."))
	for key := range approvedCommands() {
		script := strings.SplitN(key, "\x00", 2)[0]
		info, err := os.Stat(filepath.Join(root, script))
		if err != nil {
			t.Fatalf("approved script %q: %v", script, err)
		}
		if info.Mode()&0o111 == 0 {
			t.Errorf("approved script %q is not executable (mode %s); installer executes it directly", script, info.Mode())
		}
	}
}
