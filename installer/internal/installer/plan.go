package installer

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// Plan describes the ordered installer work prepared before execution.
type Plan struct {
	Flow                 Flow
	ModulePlans          []ModulePlan
	Steps                []Action
	RequiresConfirmation bool
	ManualGuidance       []ManualNextStep
	CreatedFromInventory []string
	ConfigTargets        []ManagedConfigTarget
}

// PlanOptions configures state-sensitive planning without changing safe defaults.
type PlanOptions struct {
	Root          string
	Home          string
	ConfirmBackup bool
	ConfirmRemove bool
}

// ConfigTargetState describes the inspected ownership state of a config target.
type ConfigTargetState string

const (
	ConfigTargetMissing       ConfigTargetState = "missing"
	ConfigTargetManaged       ConfigTargetState = "repo_managed"
	ConfigTargetUnmanaged     ConfigTargetState = "unmanaged"
	ConfigTargetBrokenSymlink ConfigTargetState = "broken_symlink"
	ConfigTargetUnknown       ConfigTargetState = "unknown"
)

// ManagedConfigTarget records a local config path inspected by sync planning.
type ManagedConfigTarget struct {
	ModuleID    ModuleID
	TargetPath  string
	SourcePath  string
	BackupPath  string
	State       ConfigTargetState
	SafeActions []StepKind
}

// ModulePlan groups planned actions for a module.
type ModulePlan struct {
	Module Module
	Steps  []Action
}

// PlanBuilder builds a plan while enforcing foundational safety invariants.
type PlanBuilder struct {
	plan    Plan
	stepIDs map[string]struct{}
}

// NewPlanBuilder creates a builder for a flow.
func NewPlanBuilder(flow Flow) *PlanBuilder {
	return &PlanBuilder{plan: Plan{Flow: flow}, stepIDs: map[string]struct{}{}}
}

// AddInventorySource records a repository-relative source consulted for the plan.
func (b *PlanBuilder) AddInventorySource(path string) {
	b.plan.CreatedFromInventory = append(b.plan.CreatedFromInventory, path)
}

// AddConfigTarget records an inspected config target for sync reporting.
func (b *PlanBuilder) AddConfigTarget(target ManagedConfigTarget) {
	b.plan.ConfigTargets = append(b.plan.ConfigTargets, target)
}

// AddStep appends an action step after validating command and ordering rules.
func (b *PlanBuilder) AddStep(step Action) error {
	if step.ID == "" {
		return fmt.Errorf("planned step ID must not be empty")
	}
	if _, exists := b.stepIDs[step.ID]; exists {
		return fmt.Errorf("planned step ID %q must be unique", step.ID)
	}
	if err := step.Validate(); err != nil {
		return err
	}

	if IsMutatingStepKind(step.Kind) && !b.hasPriorPreview(step.ModuleID) {
		return fmt.Errorf("mutating action %q must be preceded by a dry-run/report step", step.ID)
	}

	b.plan.Steps = append(b.plan.Steps, step)
	b.stepIDs[step.ID] = struct{}{}
	if step.RequiresConfirmation() {
		b.plan.RequiresConfirmation = true
	}
	if step.Classification == ActionManualOnly {
		b.plan.ManualGuidance = append(b.plan.ManualGuidance, ManualNextStep{
			ModuleID: step.ModuleID,
			StepID:   step.ID,
			Message:  step.Description,
		})
	}

	return nil
}

// PlannedStepIDs returns stable step identifiers in execution order.
func (p Plan) PlannedStepIDs() []string {
	ids := make([]string, 0, len(p.Steps))
	for _, step := range p.Steps {
		ids = append(ids, step.ID)
	}
	return ids
}

// Build returns the completed plan with per-module step groups populated.
func (b *PlanBuilder) Build() Plan {
	plan := b.plan
	modulePlans := make([]ModulePlan, 0, len(plan.Steps))
	moduleIndex := map[ModuleID]int{}

	for _, step := range plan.Steps {
		idx, ok := moduleIndex[step.ModuleID]
		if !ok {
			module, _ := ModuleByID(step.ModuleID)
			modulePlans = append(modulePlans, ModulePlan{Module: module})
			idx = len(modulePlans) - 1
			moduleIndex[step.ModuleID] = idx
		}
		modulePlans[idx].Steps = append(modulePlans[idx].Steps, step)
	}

	plan.ModulePlans = modulePlans
	return plan
}

// BuildPlan builds an install/report plan for all requested modules.
func BuildPlan(flow Flow, moduleIDs []ModuleID, root string) (Plan, error) {
	return BuildPlanWithOptions(flow, moduleIDs, PlanOptions{Root: root})
}

// BuildPlanWithOptions builds a state-sensitive action plan for all requested modules.
func BuildPlanWithOptions(flow Flow, moduleIDs []ModuleID, options PlanOptions) (Plan, error) {
	root := options.Root
	inventory, err := InventoryModules(root)
	if err != nil {
		return Plan{}, err
	}
	if len(moduleIDs) == 0 {
		for _, item := range inventory.Modules {
			if supportsFlow(item.Module, flow) {
				moduleIDs = append(moduleIDs, item.Module.ID)
			}
		}
	}

	builder := NewPlanBuilder(flow)
	for _, id := range moduleIDs {
		item, ok := inventory.ByModule(id)
		if !ok {
			return Plan{}, fmt.Errorf("unknown module %q", id)
		}
		if !supportsFlow(item.Module, flow) {
			continue
		}
		for _, source := range item.Sources {
			builder.AddInventorySource(source)
		}
		if err := addModuleSteps(builder, item, flow, root, options); err != nil {
			return Plan{}, err
		}
	}
	return builder.Build(), nil
}

func addModuleSteps(builder *PlanBuilder, item ModuleInventory, flow Flow, root string, options PlanOptions) error {
	module := item.Module
	switch module.ID {
	case ModuleNeovim:
		if flow == FlowSync {
			return addSyncLinkSteps(builder, module.ID, "nvim", "setup/link-nvim-config.sh", root, options)
		}
		if flow == FlowUpgrade {
			return addNeovimUpgradeSteps(builder, module.ID)
		}
		if err := builder.AddStep(Action{ID: "nvim-validate", ModuleID: module.ID, Kind: StepValidate, Phase: PhasePreInstall, Classification: ActionAutomatic, Command: mustApprovedCommand("setup/validate-nvim-deps.sh", "--preflight"), Description: "Preflight Neovim dependencies without treating installable Homebrew or Mason packages as failures.", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusPending, StatusOptional, StatusFailed}}); err != nil {
			return err
		}
		if err := builder.AddStep(Action{ID: "nvim-bootstrap-dry-run", ModuleID: module.ID, Kind: StepDryRun, Phase: PhasePreInstall, Classification: ActionDryRunReportOnly, Command: mustApprovedCommand("setup/bootstrap-nvim-deps.sh", "--dry-run"), Description: "Preview supported Neovim dependency installation without changing the machine.", ExpectedStatuses: []ActionStatus{StatusSkipped, StatusManual, StatusOptional, StatusPending}}); err != nil {
			return err
		}
		if flow == FlowInstall {
			if err := builder.AddStep(Action{ID: "nvim-bootstrap-install", ModuleID: module.ID, Kind: StepInstall, Phase: PhaseInstall, Classification: ActionConfirmationRequired, Command: mustApprovedCommand("setup/bootstrap-nvim-deps.sh", "--install"), Description: "Install supported missing required Neovim dependencies after confirmation.", ExpectedStatuses: []ActionStatus{StatusChanged, StatusSkipped, StatusManual, StatusPending, StatusFailed}}); err != nil {
				return err
			}
			if err := builder.AddStep(Action{ID: "nvim-validate-post-install", ModuleID: module.ID, Kind: StepValidate, Phase: PhasePostInstall, Classification: ActionAutomatic, Command: mustApprovedCommand("setup/validate-nvim-deps.sh", "--post-install"), Description: "Verify Homebrew prerequisites and report Mason packages pending the first interactive Neovim startup.", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusPending, StatusOptional, StatusMissing, StatusFailed}}); err != nil {
				return err
			}
		}
		return addLinkSteps(builder, module.ID, "nvim", "setup/link-nvim-config.sh", flow)
	case ModuleZsh:
		if flow == FlowSync {
			return addSyncLinkSteps(builder, module.ID, "zsh", "setup/link-zsh-config.sh", root, options)
		}
		if err := builder.AddStep(Action{ID: "zsh-validate", ModuleID: module.ID, Kind: StepValidate, Phase: PhasePreInstall, Classification: ActionAutomatic, Command: mustApprovedCommand("setup/validate-zsh-config.sh"), Description: "Validate zsh config and dependency readiness (Oh My Zsh + Powerlevel10k lean, no third-party autocomplete).", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusOptional, StatusMissing, StatusFailed}}); err != nil {
			return err
		}
		if err := builder.AddStep(Action{ID: "zsh-bootstrap-dry-run", ModuleID: module.ID, Kind: StepDryRun, Phase: PhasePreInstall, Classification: ActionDryRunReportOnly, Command: mustApprovedCommand("setup/bootstrap-zsh-deps.sh", "--dry-run"), Description: "Preview supported zsh dependency installation without changing the machine.", ExpectedStatuses: []ActionStatus{StatusSkipped, StatusManual, StatusOptional, StatusFailed}}); err != nil {
			return err
		}
		if flow == FlowInstall {
			if err := builder.AddStep(Action{ID: "zsh-bootstrap-install", ModuleID: module.ID, Kind: StepInstall, Phase: PhaseInstall, Classification: ActionConfirmationRequired, Command: mustApprovedCommand("setup/bootstrap-zsh-deps.sh", "--install"), Description: "Install missing required zsh dependencies (zsh, Oh My Zsh, Powerlevel10k lean, fzf, zoxide, atuin) after confirmation.", ExpectedStatuses: []ActionStatus{StatusChanged, StatusSkipped, StatusManual, StatusFailed}}); err != nil {
				return err
			}
			if err := builder.AddStep(Action{ID: "zsh-validate-post-install", ModuleID: module.ID, Kind: StepValidate, Phase: PhasePostInstall, Classification: ActionAutomatic, Command: mustApprovedCommand("setup/validate-zsh-config.sh"), Description: "Verify zsh prerequisites and idempotent zshrc sourcing after installation.", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusOptional, StatusMissing, StatusFailed}}); err != nil {
				return err
			}
		}
		return addLinkSteps(builder, module.ID, "zsh", "setup/link-zsh-config.sh", flow)
	case ModuleGhostty:
		if flow == FlowSync {
			return addSyncLinkSteps(builder, module.ID, "ghostty", "setup/link-ghostty-config.sh", root, options)
		}
		if flow == FlowUpgrade {
			return addGhosttyUpgradeSteps(builder, module.ID)
		}
		if err := builder.AddStep(Action{ID: "ghostty-validate", ModuleID: module.ID, Kind: StepValidate, Phase: PhasePreInstall, Classification: ActionAutomatic, Command: mustApprovedCommand("setup/validate-ghostty-config.sh"), Description: "Validate Ghostty files and dependency readiness.", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusMissing, StatusOptional, StatusFailed}}); err != nil {
			return err
		}
		if err := builder.AddStep(Action{ID: "ghostty-bootstrap-dry-run", ModuleID: module.ID, Kind: StepDryRun, Phase: PhasePreInstall, Classification: ActionDryRunReportOnly, Command: mustApprovedCommand("setup/bootstrap-ghostty-deps.sh", "--dry-run"), Description: "Preview Ghostty.app and IosevkaTerm Nerd Font installation without changing the machine.", ExpectedStatuses: []ActionStatus{StatusSkipped, StatusManual, StatusOptional, StatusFailed}}); err != nil {
			return err
		}
		if flow == FlowInstall {
			if err := builder.AddStep(Action{ID: "ghostty-bootstrap-install", ModuleID: module.ID, Kind: StepInstall, Phase: PhaseInstall, Classification: ActionConfirmationRequired, Command: mustApprovedCommand("setup/bootstrap-ghostty-deps.sh", "--install"), Description: "Install Ghostty.app and IosevkaTerm Nerd Font through Homebrew casks after confirmation.", ExpectedStatuses: []ActionStatus{StatusChanged, StatusSkipped, StatusManual, StatusFailed}}); err != nil {
				return err
			}
			if err := builder.AddStep(Action{ID: "ghostty-validate-post-install", ModuleID: module.ID, Kind: StepValidate, Phase: PhasePostInstall, Classification: ActionAutomatic, Command: mustApprovedCommand("setup/validate-ghostty-config.sh"), Description: "Verify Ghostty.app and IosevkaTerm Nerd Font after installation.", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusMissing, StatusOptional, StatusFailed}}); err != nil {
				return err
			}
		}
		return addLinkSteps(builder, module.ID, "ghostty", "setup/link-ghostty-config.sh", flow)
	case ModuleBrowsers:
		if flow == FlowUpgrade {
			return addBrowsersUpgradeSteps(builder, module.ID)
		}
		if err := builder.AddStep(Action{ID: "browsers-validate", ModuleID: module.ID, Kind: StepValidate, Phase: PhasePreInstall, Classification: ActionAutomatic, Command: mustApprovedCommand("setup/validate-browsers.sh"), Description: "Detect required Google Chrome and Brave Browser applications.", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusMissing, StatusOptional, StatusFailed}}); err != nil {
			return err
		}
		if err := builder.AddStep(Action{ID: "browsers-bootstrap-dry-run", ModuleID: module.ID, Kind: StepDryRun, Phase: PhasePreInstall, Classification: ActionDryRunReportOnly, Command: mustApprovedCommand("setup/bootstrap-browsers-deps.sh", "--dry-run"), Description: "Preview Chrome and Brave Homebrew cask installation without changing the machine.", ExpectedStatuses: []ActionStatus{StatusSkipped, StatusManual, StatusOptional, StatusFailed}}); err != nil {
			return err
		}
		if flow == FlowInstall {
			if err := builder.AddStep(Action{ID: "browsers-bootstrap-install", ModuleID: module.ID, Kind: StepInstall, Phase: PhaseInstall, Classification: ActionConfirmationRequired, Command: mustApprovedCommand("setup/bootstrap-browsers-deps.sh", "--install"), Description: "Install missing required browsers through Homebrew casks after confirmation.", ExpectedStatuses: []ActionStatus{StatusChanged, StatusSkipped, StatusManual, StatusFailed}}); err != nil {
				return err
			}
			if err := builder.AddStep(Action{ID: "browsers-validate-post-install", ModuleID: module.ID, Kind: StepValidate, Phase: PhasePostInstall, Classification: ActionAutomatic, Command: mustApprovedCommand("setup/validate-browsers.sh"), Description: "Verify Chrome and Brave Browser after installation.", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusMissing, StatusOptional, StatusFailed}}); err != nil {
				return err
			}
		}
		return nil
	case ModuleTmux:
		if err := addTmuxSteps(builder, flow, root, options); err != nil {
			return err
		}
		return addManualStep(builder, module.ID, "tmux-tpm-manual-guidance", "Install TPM plugins and press prefix + I manually inside tmux; keyboard/VIA steps remain manual.")
	case ModuleGit:
		return addGeneratedConfigSteps(builder, module.ID, "git", "setup/validate-git-config.sh", "setup/link-git-config.sh", flow, root, options)
	case ModuleLazygit:
		return addGeneratedConfigSteps(builder, module.ID, "lazygit", "setup/validate-lazygit-config.sh", "setup/link-lazygit-config.sh", flow, root, options)
	case ModuleKeyboard:
		return addManualStep(builder, module.ID, "keyboard-manual-guidance", "Import keyboard/iris_rev__5.json manually through VIA; the installer must not automate hardware layout changes.")
	default:
		return fmt.Errorf("unsupported module %q", module.ID)
	}
}

func addTmuxSteps(builder *PlanBuilder, flow Flow, root string, options PlanOptions) error {
	moduleID := ModuleTmux
	if flow == FlowSync {
		return addSyncLinkSteps(builder, moduleID, "tmux", "setup/link-tmux-config.sh", root, options)
	}
	if err := builder.AddStep(Action{ID: "tmux-validate", ModuleID: moduleID, Kind: StepValidate, Phase: PhasePreInstall, Classification: ActionAutomatic, Command: mustApprovedCommand("setup/validate-tmux-config.sh"), Description: "Validate tmux config and dependency readiness.", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusMissing, StatusFailed}}); err != nil {
		return err
	}
	if err := builder.AddStep(Action{ID: "tmux-bootstrap-dry-run", ModuleID: moduleID, Kind: StepDryRun, Phase: PhasePreInstall, Classification: ActionDryRunReportOnly, Command: mustApprovedCommand("setup/bootstrap-tmux-deps.sh", "--dry-run"), Description: "Preview tmux installation through Homebrew or APT without changing the machine.", ExpectedStatuses: []ActionStatus{StatusSkipped, StatusManual, StatusOptional, StatusFailed}}); err != nil {
		return err
	}
	if flow == FlowInstall {
		if err := builder.AddStep(Action{ID: "tmux-bootstrap-install", ModuleID: moduleID, Kind: StepInstall, Phase: PhaseInstall, Classification: ActionConfirmationRequired, Command: mustApprovedCommand("setup/bootstrap-tmux-deps.sh", "--install"), Description: "Install missing required tmux through Homebrew or APT after confirmation.", ExpectedStatuses: []ActionStatus{StatusChanged, StatusSkipped, StatusManual, StatusFailed}}); err != nil {
			return err
		}
		if err := builder.AddStep(Action{ID: "tmux-validate-post-install", ModuleID: moduleID, Kind: StepValidate, Phase: PhasePostInstall, Classification: ActionAutomatic, Command: mustApprovedCommand("setup/validate-tmux-config.sh"), Description: "Verify tmux and Tmux/tmux.conf after installation.", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusMissing, StatusFailed}}); err != nil {
			return err
		}
	}
	return addLinkSteps(builder, moduleID, "tmux", "setup/link-tmux-config.sh", flow)
}

func addGeneratedConfigSteps(builder *PlanBuilder, moduleID ModuleID, prefix, validator, linker string, flow Flow, root string, options PlanOptions) error {
	if flow == FlowSync {
		return addSyncLinkSteps(builder, moduleID, prefix, linker, root, options)
	}
	if err := builder.AddStep(Action{ID: prefix + "-validate", ModuleID: moduleID, Kind: StepValidate, Phase: PhasePreInstall, Classification: ActionAutomatic, Command: mustApprovedCommand(validator), Description: "Validate canonical " + string(moduleID) + " config and resolved editor coherence.", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusSkipped, StatusFailed}}); err != nil {
		return err
	}
	if err := builder.AddStep(Action{ID: prefix + "-editor-preview", ModuleID: moduleID, Kind: StepDryRun, Phase: PhasePreInstall, Classification: ActionDryRunReportOnly, Command: mustApprovedCommand("setup/resolve-editor.sh"), Description: "Preview resolved editor (nvim with vim fallback) without changing the machine.", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusFailed}}); err != nil {
		return err
	}
	return addLinkSteps(builder, moduleID, prefix, linker, flow)
}

func addNeovimUpgradeSteps(builder *PlanBuilder, moduleID ModuleID) error {
	if err := builder.AddStep(Action{ID: "nvim-upgrade-preview", ModuleID: moduleID, Kind: StepDryRun, Phase: PhasePreInstall, Classification: ActionDryRunReportOnly, Command: mustApprovedCommand("setup/bootstrap-nvim-deps.sh", "--dry-run"), Description: "Preview supported Neovim tool upgrades and report optional, Mason-backed, AWS/external, and manual items.", ExpectedStatuses: []ActionStatus{StatusChanged, StatusSkipped, StatusOptional, StatusManual, StatusPending, StatusFailed}}); err != nil {
		return err
	}
	return builder.AddStep(Action{ID: "nvim-upgrade-supported", ModuleID: moduleID, Kind: StepUpgrade, Phase: PhaseInstall, Classification: ActionConfirmationRequired, Command: mustApprovedCommand("setup/bootstrap-nvim-deps.sh", "--install"), Description: "Upgrade/install supported Neovim tools after confirmation; manual-only tooling remains guidance.", ExpectedStatuses: []ActionStatus{StatusChanged, StatusSkipped, StatusOptional, StatusManual, StatusPending, StatusFailed}})
}

func addGhosttyUpgradeSteps(builder *PlanBuilder, moduleID ModuleID) error {
	return builder.AddStep(Action{ID: "ghostty-upgrade-report", ModuleID: moduleID, Kind: StepValidate, Phase: PhasePreInstall, Classification: ActionAutomatic, Command: mustApprovedCommand("setup/validate-ghostty-config.sh"), Description: "Report Ghostty readiness; app upgrades remain external to the installer.", ExpectedStatuses: []ActionStatus{StatusUnchanged, StatusOptional, StatusManual, StatusFailed}})
}

func addBrowsersUpgradeSteps(builder *PlanBuilder, moduleID ModuleID) error {
	if err := builder.AddStep(Action{ID: "browsers-upgrade-preview", ModuleID: moduleID, Kind: StepDryRun, Phase: PhasePreInstall, Classification: ActionDryRunReportOnly, Command: mustApprovedCommand("setup/bootstrap-browsers-deps.sh", "--dry-run"), Description: "Preview browser installations and report manual Linux guidance.", ExpectedStatuses: []ActionStatus{StatusChanged, StatusSkipped, StatusOptional, StatusManual, StatusFailed}}); err != nil {
		return err
	}
	return builder.AddStep(Action{ID: "browsers-upgrade-supported", ModuleID: moduleID, Kind: StepUpgrade, Phase: PhaseInstall, Classification: ActionConfirmationRequired, Command: mustApprovedCommand("setup/bootstrap-browsers-deps.sh", "--install"), Description: "Install or upgrade missing required browsers through Homebrew casks after confirmation.", ExpectedStatuses: []ActionStatus{StatusChanged, StatusSkipped, StatusOptional, StatusManual, StatusFailed}})
}

func addSyncLinkSteps(builder *PlanBuilder, moduleID ModuleID, prefix, script, root string, options PlanOptions) error {
	target, err := inspectManagedConfigTarget(moduleID, root, options.Home)
	if err != nil {
		return err
	}
	builder.AddConfigTarget(target)

	if err := builder.AddStep(Action{ID: prefix + "-link-dry-run", ModuleID: moduleID, Kind: StepDryRun, Phase: PhaseLink, Classification: ActionDryRunReportOnly, Command: mustApprovedCommand(script, "--dry-run"), Description: "Inspect repository-managed config target and report managed, unmanaged, missing, broken, skipped, or failed state.", ExpectedStatuses: []ActionStatus{StatusManaged, StatusUnmanaged, StatusMissing, StatusSkipped, StatusFailed}}); err != nil {
		return err
	}

	switch target.State {
	case ConfigTargetMissing:
		return builder.AddStep(Action{ID: prefix + "-link-apply", ModuleID: moduleID, Kind: StepSync, Phase: PhaseLink, Classification: ActionConfirmationRequired, Command: mustApprovedCommand(script, "--apply"), Description: "Create repository-managed config link after confirmation.", ExpectedStatuses: []ActionStatus{StatusChanged, StatusManaged, StatusSkipped, StatusFailed}})
	case ConfigTargetManaged:
		if options.ConfirmRemove {
			return addRemoveStep(builder, moduleID, prefix, script)
		}
		return nil
	case ConfigTargetUnmanaged, ConfigTargetBrokenSymlink:
		if options.ConfirmBackup {
			return builder.AddStep(Action{ID: prefix + "-link-backup-apply", ModuleID: moduleID, Kind: StepBackup, Phase: PhaseLink, Classification: ActionConfirmationRequired, Command: mustApprovedCommand(script, "--apply", "--backup"), Description: "Back up unmanaged or broken config target before linking; this requires explicit backup confirmation.", ExpectedStatuses: []ActionStatus{StatusBackedUp, StatusChanged, StatusFailed}})
		}
		return addManualStep(builder, moduleID, prefix+"-backup-required", "Unmanaged or broken config target detected; sync refuses overwrite until backup is explicitly confirmed.")
	default:
		return addManualStep(builder, moduleID, prefix+"-sync-review-required", "Config target state is unknown; inspect it manually before running sync.")
	}
}

func removeLinkCommand(script string) []string {
	if script == "setup/link-nvim-config.sh" {
		return mustApprovedCommand(script, "--apply", "--remove")
	}
	return mustApprovedCommand(script, "--remove")
}

func addRemoveStep(builder *PlanBuilder, moduleID ModuleID, prefix, script string) error {
	label := string(moduleID)
	if moduleID == ModuleGhostty {
		label = "Ghostty"
	}
	return builder.AddStep(Action{ID: prefix + "-link-remove", ModuleID: moduleID, Kind: StepRemove, Phase: PhaseLink, Classification: ActionConfirmationRequired, Command: removeLinkCommand(script), Description: fmt.Sprintf("Remove only repository-managed %s config after confirmation.", label), ExpectedStatuses: []ActionStatus{StatusRemoved, StatusSkipped, StatusFailed}})
}

func addLinkSteps(builder *PlanBuilder, moduleID ModuleID, prefix, script string, flow Flow) error {
	if err := builder.AddStep(Action{ID: prefix + "-link-dry-run", ModuleID: moduleID, Kind: StepDryRun, Phase: PhaseLink, Classification: ActionDryRunReportOnly, Command: mustApprovedCommand(script, "--dry-run"), Description: "Preview repository-managed config linking and unmanaged target conflicts.", ExpectedStatuses: []ActionStatus{StatusChanged, StatusSkipped, StatusManaged, StatusUnmanaged, StatusFailed}}); err != nil {
		return err
	}
	if flow != FlowInstall && flow != FlowSync {
		return nil
	}
	if err := builder.AddStep(Action{ID: prefix + "-link-backup-apply", ModuleID: moduleID, Kind: StepBackup, Phase: PhaseLink, Classification: ActionConfirmationRequired, Command: mustApprovedCommand(script, "--apply", "--backup"), Description: "Back up any existing local config automatically before linking after you confirm installation.", ExpectedStatuses: []ActionStatus{StatusBackedUp, StatusChanged, StatusSkipped, StatusManaged, StatusFailed}}); err != nil {
		return err
	}
	if flow == FlowInstall {
		return nil
	}
	return builder.AddStep(Action{ID: prefix + "-link-remove", ModuleID: moduleID, Kind: StepRemove, Phase: PhaseLink, Classification: ActionConfirmationRequired, Command: removeLinkCommand(script), Description: "Remove only repository-managed config after confirmation.", ExpectedStatuses: []ActionStatus{StatusRemoved, StatusSkipped, StatusFailed}})
}

func inspectManagedConfigTarget(moduleID ModuleID, root, home string) (ManagedConfigTarget, error) {
	if root == "" {
		root = "."
	}
	if home == "" {
		var err error
		home, err = os.UserHomeDir()
		if err != nil {
			return ManagedConfigTarget{}, err
		}
	}

	var target ManagedConfigTarget
	target.ModuleID = moduleID
	switch moduleID {
	case ModuleNeovim:
		target.SourcePath = filepath.Join(root, "nvim")
		target.TargetPath = filepath.Join(home, ".config", "nvim")
	case ModuleZsh:
		target.SourcePath = filepath.Join(root, "zsh", ".zshrc")
		target.TargetPath = filepath.Join(home, ".zshrc")
	case ModuleGhostty:
		target.SourcePath = filepath.Join(root, "ghostty", "config.ghostty")
		target.TargetPath = filepath.Join(home, "Library", "Application Support", "com.mitchellh.ghostty", "config.ghostty")
	case ModuleTmux:
		target.SourcePath = filepath.Join(root, "Tmux", "tmux.conf")
		target.TargetPath = filepath.Join(home, ".tmux.conf")
	case ModuleGit:
		target.SourcePath = filepath.Join(root, "git", "gitconfig")
		target.TargetPath = filepath.Join(home, ".gitconfig")
	case ModuleLazygit:
		target.SourcePath = filepath.Join(root, "lazygit", "config.yml")
		target.TargetPath = filepath.Join(home, "Library", "Application Support", "lazygit", "config.yml")
	default:
		return ManagedConfigTarget{}, fmt.Errorf("module %q has no managed sync target", moduleID)
	}

	info, err := os.Lstat(target.TargetPath)
	if err != nil {
		if os.IsNotExist(err) {
			target.State = ConfigTargetMissing
			target.SafeActions = []StepKind{StepSync}
			return target, nil
		}
		target.State = ConfigTargetUnknown
		return target, nil
	}
	if info.Mode()&os.ModeSymlink != 0 {
		linkTarget, err := os.Readlink(target.TargetPath)
		if err != nil {
			target.State = ConfigTargetUnknown
			return target, nil
		}
		if filepath.Clean(linkTarget) == filepath.Clean(target.SourcePath) {
			target.State = ConfigTargetManaged
			target.SafeActions = []StepKind{StepRemove}
			return target, nil
		}
		if _, err := os.Stat(target.TargetPath); os.IsNotExist(err) {
			target.State = ConfigTargetBrokenSymlink
			target.SafeActions = []StepKind{StepBackup}
			target.BackupPath = plannedBackupPath(moduleID, home, time.Now(), pathExists)
			return target, nil
		}
	}

	if (moduleID == ModuleGit || moduleID == ModuleLazygit) && info.Mode()&os.ModeSymlink == 0 {
		content, err := os.ReadFile(target.TargetPath)
		if err == nil && strings.Contains(string(content), "# managed by dotfiles-installer") {
			target.State = ConfigTargetManaged
			target.SafeActions = []StepKind{StepRemove}
			return target, nil
		}
	}

	target.State = ConfigTargetUnmanaged
	target.SafeActions = []StepKind{StepBackup}
	target.BackupPath = plannedBackupPath(moduleID, home, time.Now(), pathExists)
	return target, nil
}

func plannedBackupPath(moduleID ModuleID, home string, at time.Time, exists func(string) bool) string {
	timestamp := at.Format("20060102-150405")
	var candidate string
	switch moduleID {
	case ModuleZsh:
		candidate = filepath.Join(home, ".dotfiles_backup", "zsh", ".zshrc-"+timestamp)
	case ModuleGhostty:
		candidate = filepath.Join(home, ".dotfiles_backup", "ghostty", "config.ghostty-"+timestamp)
	case ModuleTmux:
		candidate = filepath.Join(home, ".dotfiles_backup", "tmux", ".tmux.conf-"+timestamp)
	case ModuleGit:
		candidate = filepath.Join(home, ".dotfiles_backup", "git", ".gitconfig-"+timestamp)
	case ModuleLazygit:
		candidate = filepath.Join(home, ".dotfiles_backup", "lazygit", "config.yml-"+timestamp)
	default:
		candidate = filepath.Join(home, ".dotfiles_backup", string(moduleID)+"-"+timestamp)
	}
	return nextAvailableBackupPath(candidate, exists)
}

func nextAvailableBackupPath(candidate string, exists func(string) bool) string {
	if exists == nil || !exists(candidate) {
		return candidate
	}
	for suffix := 1; ; suffix++ {
		next := fmt.Sprintf("%s-%d", candidate, suffix)
		if !exists(next) {
			return next
		}
	}
}

func pathExists(path string) bool {
	_, err := os.Lstat(path)
	return err == nil
}

func addManualStep(builder *PlanBuilder, moduleID ModuleID, id, message string) error {
	message = strings.TrimSpace(message)
	return builder.AddStep(Action{ID: id, ModuleID: moduleID, Kind: StepManualGuidance, Phase: PhaseManual, Classification: ActionManualOnly, Description: message, ExpectedStatuses: []ActionStatus{StatusManual}})
}

func supportsFlow(module Module, flow Flow) bool {
	for _, supported := range module.SupportedFlows {
		if supported == flow {
			return true
		}
	}
	return false
}

func (b *PlanBuilder) hasPriorPreview(moduleID ModuleID) bool {
	for _, step := range b.plan.Steps {
		if step.ModuleID == moduleID && IsPreviewStepKind(step.Kind) {
			return true
		}
	}

	return false
}
