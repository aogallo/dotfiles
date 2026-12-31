package installer

import (
	"strings"
	"testing"

	"github.com/aogallo/dotfiles/installer/internal/runner"
)

func TestBuildReportNormalizesStatusesBackupsLogsAndExitCode(t *testing.T) {
	t.Parallel()

	plan, err := BuildPlan(FlowInstall, []ModuleID{ModuleNeovim, ModuleZsh, ModuleGhostty, ModuleTmux, ModuleKeyboard}, "../../..")
	if err != nil {
		t.Fatalf("BuildPlan() error = %v", err)
	}

	results := map[string]runner.Result{
		"nvim-validate":             {Stdout: "missing  TypeScript native preview (tsgo) [required]\noptional AWS SAM CLI (sam) [missing, non-blocking]\n", ExitCode: 1},
		"nvim-bootstrap-dry-run":    {Stdout: "manual   JSON language server: install via Mason\nmanual   AWS CloudFormation language server: Download bundle\n", ExitCode: 0},
		"ghostty-link-dry-run":      {Stdout: "State: unmanaged\nconflict target exists and is not managed by this repository: /tmp/config.ghostty\nskip     backup required before apply\n", ExitCode: 0},
		"ghostty-link-backup-apply": {Stdout: "backup   /tmp/config.ghostty-1\nSummary: 1 changed, 0 skipped, 0 failed\n", ExitCode: 0},
	}

	report := BuildReport(plan, results)

	if report.Totals.Failed == 0 || report.ExitCode != ExitFailure {
		t.Fatalf("failed total=%d exit=%d, want failure exit", report.Totals.Failed, report.ExitCode)
	}
	if report.Totals.NeedsReview != 1 {
		t.Fatalf("needs review total=%d, want 1", report.Totals.NeedsReview)
	}
	for _, status := range []ActionStatus{StatusFailed, StatusManual, StatusUnmanaged, StatusBackedUp} {
		if !reportHasStatus(report, status) {
			t.Fatalf("report missing status %q in %#v", status, report.Items)
		}
	}
	if got := reportItemsForStep(report, "nvim-validate"); len(got) != 1 {
		t.Fatalf("nvim-validate emitted %d items, want one summary item: %#v", len(got), got)
	}
	notDetected := dependencyNotes(report.NeovimDependencies.NotDetected)
	if notDetected["tsgo"] != "missing required" || notDetected["sam"] != "optional" {
		t.Fatalf("Neovim not-detected section = %#v, want tsgo missing required and sam optional", report.NeovimDependencies.NotDetected)
	}
	if len(report.Backups) != 1 || report.Backups[0].BackupPath != "/tmp/config.ghostty-1" {
		t.Fatalf("Backups = %#v, want parsed backup path", report.Backups)
	}
	if report.Backups[0].SourceTarget == "" || !strings.Contains(report.Backups[0].RestoreGuidance, "To restore") || !strings.Contains(report.Backups[0].RestoreGuidance, report.Backups[0].BackupPath) {
		t.Fatalf("backup restore guidance = %#v, want source target and actionable restore text", report.Backups[0])
	}
	if len(report.ManualNextSteps) == 0 {
		t.Fatal("ManualNextSteps should include manual-only and report-only guidance")
	}
	if !strings.Contains(report.RawLogs["nvim-validate"].Stdout, "tsgo") {
		t.Fatalf("raw logs did not preserve command stdout: %#v", report.RawLogs)
	}
}

func TestBuildReportDoesNotCountNeedsReviewAsFailed(t *testing.T) {
	t.Parallel()

	plan := Plan{Flow: FlowSync, Steps: []Action{{
		ID: "zsh-link-dry-run", ModuleID: ModuleZsh, Kind: StepDryRun,
		Classification: ActionDryRunReportOnly,
		Command:        []string{"setup/link-zsh-config.sh", "--dry-run"},
		Description:    "Preview zsh config linking.",
	}}}
	results := map[string]runner.Result{
		"zsh-link-dry-run": {
			Stdout:   "State: unmanaged\nconflict target exists and is not managed by this repository: /tmp/.zshrc\nskip     backup required before apply; rerun with --apply --backup\n",
			ExitCode: 0,
		},
	}

	report := BuildReport(plan, results)

	if report.Totals.NeedsReview != 1 || report.Totals.Failed != 0 || report.Totals.Skipped != 1 {
		t.Fatalf("totals=%#v, want one needs-review, one skipped, zero failed", report.Totals)
	}
	if report.ExitCode != ExitSuccess {
		t.Fatalf("exit code = %d, want success", report.ExitCode)
	}
}

func TestBuildReportTreatsMasonDependenciesAsPending(t *testing.T) {
	t.Parallel()

	plan := Plan{Flow: FlowInstall, Steps: []Action{{
		ID: "nvim-validate-post-install", ModuleID: ModuleNeovim, Kind: StepValidate,
		Classification: ActionAutomatic, Description: "Validate Neovim dependencies.",
	}}}
	results := map[string]runner.Result{
		"nvim-validate-post-install": {
			Stdout:   "pending  VTSLS language server (vtsls) [Mason first interactive Neovim startup]\\nSummary: 31 checked, 0 required missing, 0 pending install, 8 pending Mason, 21 optional missing\\n",
			ExitCode: 0,
		},
	}

	report := BuildReport(plan, results)
	if report.Totals.Pending != 1 || report.Totals.Failed != 0 || report.ExitCode != ExitSuccess {
		t.Fatalf("totals=%#v exit=%d, want one pending, no failures, success", report.Totals, report.ExitCode)
	}
	if !reportHasDetails(report, StatusPending, "first interactive Neovim startup") {
		t.Fatalf("report missing Mason startup guidance: %#v", report.Items)
	}
}

func TestBuildUpgradeReportNormalizesToolCategories(t *testing.T) {
	t.Parallel()

	plan := Plan{
		Flow: FlowUpgrade,
		Steps: []Action{
			{ID: "nvim-upgrade-supported", ModuleID: ModuleNeovim, Kind: StepUpgrade, Classification: ActionConfirmationRequired, Description: "Upgrade supported Neovim dependencies."},
			{ID: "nvim-upgrade-preview", ModuleID: ModuleNeovim, Kind: StepDryRun, Classification: ActionDryRunReportOnly, Description: "Preview Neovim upgrades."},
			{ID: "tmux-manual-guidance", ModuleID: ModuleTmux, Kind: StepManualGuidance, Classification: ActionManualOnly, Description: "Install TPM plugins manually."},
		},
	}
	results := map[string]runner.Result{
		"nvim-upgrade-supported": {
			Stdout: strings.Join([]string{
				"run      brew upgrade ripgrep",
				"skip     fd already current",
				"optional shfmt [missing, non-blocking]",
				"manual   Mason manages lua-language-server",
				"external AWS SAM CLI requires manual bundle repair",
			}, "\n"),
			Stderr:   "failed   shellcheck upgrade failed",
			ExitCode: 1,
		},
	}

	report := BuildReport(plan, results)

	for _, status := range []ActionStatus{StatusChanged, StatusSkipped, StatusFailed, StatusOptional, StatusManual} {
		if !reportHasStatus(report, status) {
			t.Fatalf("upgrade report missing status %q in %#v", status, report.Items)
		}
	}
	if !reportHasDetails(report, StatusManual, "Mason") {
		t.Fatalf("upgrade report should keep Mason-backed manual detail: %#v", report.Items)
	}
	if !reportHasDetails(report, StatusOptional, "AWS") || !reportHasDetails(report, StatusOptional, "external") {
		t.Fatalf("upgrade report should mark AWS/external entries optional: %#v", report.Items)
	}
	if report.ExitCode != ExitFailure {
		t.Fatalf("ExitCode = %d, want failure", report.ExitCode)
	}
}

func TestBuildReportAccountsForPlannedStepsWithoutResults(t *testing.T) {
	t.Parallel()

	plan := Plan{
		Flow: FlowInstall,
		Steps: []Action{
			{ID: "preview", ModuleID: ModuleNeovim, Kind: StepDryRun, Classification: ActionDryRunReportOnly, Description: "Preview changes."},
			{ID: "install", ModuleID: ModuleNeovim, Kind: StepInstall, Classification: ActionConfirmationRequired, Command: []string{"setup/bootstrap-nvim-deps.sh", "--install"}, Description: "Install tools."},
			{ID: "manual", ModuleID: ModuleTmux, Kind: StepManualGuidance, Classification: ActionManualOnly, Description: "Install TPM manually."},
		},
	}

	report := BuildReport(plan, map[string]runner.Result{})

	if report.Totals.Skipped != 1 {
		t.Fatalf("skipped total = %d, want preview accounted as skipped", report.Totals.Skipped)
	}
	if report.Totals.Cancelled != 1 {
		t.Fatalf("cancelled total = %d, want incomplete install accounted", report.Totals.Cancelled)
	}
	if report.Totals.Manual != 1 {
		t.Fatalf("manual total = %d, want manual step accounted", report.Totals.Manual)
	}
	if report.ExitCode != ExitFailure {
		t.Fatalf("ExitCode = %d, want failure when planned work is incomplete", report.ExitCode)
	}
	if !reportHasDetails(report, StatusCancelled, "Rerun the installer from a terminal") {
		t.Fatalf("cancelled item should include launch guidance: %#v", report.Items)
	}
}

func TestBuildReportAccountsFailedAndSkippedCommandOutcomes(t *testing.T) {
	t.Parallel()

	plan := Plan{Flow: FlowInstall, Steps: []Action{
		{ID: "failed", ModuleID: ModuleNeovim, Kind: StepInstall, Classification: ActionConfirmationRequired, Description: "Install tools."},
		{ID: "skipped", ModuleID: ModuleGhostty, Kind: StepSync, Classification: ActionConfirmationRequired, Description: "Link Ghostty."},
	}}
	results := map[string]runner.Result{
		"failed":  {ExitCode: 7},
		"skipped": {Stdout: "skip     already managed", ExitCode: 0},
	}

	report := BuildReport(plan, results)

	if report.Totals.Failed != 1 || report.Totals.Skipped != 1 {
		t.Fatalf("totals = %#v, want one failed and one skipped", report.Totals)
	}
	if !reportHasDetails(report, StatusFailed, "rerun the installer from a terminal") {
		t.Fatalf("failed item missing recovery detail: %#v", report.Items)
	}
	if !reportHasDetails(report, StatusSkipped, "already managed") {
		t.Fatalf("skipped item missing command detail: %#v", report.Items)
	}
	if report.ExitCode != ExitFailure {
		t.Fatalf("ExitCode = %d, want failure", report.ExitCode)
	}
}

func TestBuildReportSummarizesNeovimDependenciesInTwoSections(t *testing.T) {
	t.Parallel()

	plan := Plan{Flow: FlowInstall, Steps: []Action{
		{ID: "nvim-validate-post-install", ModuleID: ModuleNeovim, Kind: StepValidate, Classification: ActionAutomatic, Command: mustApprovedCommand("setup/validate-nvim-deps.sh", "--post-install"), Description: "Validate Neovim dependencies."},
		{ID: "nvim-bootstrap-dry-run", ModuleID: ModuleNeovim, Kind: StepDryRun, Classification: ActionDryRunReportOnly, Command: mustApprovedCommand("setup/bootstrap-nvim-deps.sh", "--dry-run"), Description: "Preview Neovim bootstrap."},
	}}
	results := map[string]runner.Result{
		"nvim-validate-post-install": {Stdout: strings.Join([]string{
			"Neovim dependency validation",
			"Mode: post-install",
			"ok       Neovim application (nvim)",
			"ok       Go test runner (go)",
			"pending  Go language server (gopls) [Mason first interactive Neovim startup]",
			"         source: mason",
			"         install: Mason package: gopls",
			"pending  SQL language server (sqls) [Mason first interactive Neovim startup]",
			"optional ShellCheck (shellcheck) [installable, missing, non-blocking]",
			"manual   Ty (ty) [manual/external, non-blocking] Use the installer at https://astral.sh/ty",
			"Summary: 6 checked, 0 required missing, 0 pending install, 2 pending Mason, 1 optional missing, 0 required manual",
			"Categories: mason=2 installable=3 manual=1",
		}, "\n")},
		"nvim-bootstrap-dry-run": {Stdout: "ok       Neovim application (nvim)\nok       Go language server (gopls)\nskip     ShellCheck (shellcheck) [optional]\n"},
	}

	report := BuildReport(plan, results)

	if got := len(report.Items); got != 2 {
		t.Fatalf("report emitted %d items, want one summary item per step: %#v", got, report.Items)
	}
	if report.Totals.Pending != 1 || report.Totals.Failed != 0 || report.ExitCode != ExitSuccess {
		t.Fatalf("totals=%#v exit=%d, want one pending summary item and success", report.Totals, report.ExitCode)
	}
	if !reportHasDetails(report, StatusPending, "first interactive Neovim startup") {
		t.Fatalf("pending summary missing Mason first startup guidance: %#v", report.Items)
	}

	detected := make([]string, 0, len(report.NeovimDependencies.Detected))
	for _, entry := range report.NeovimDependencies.Detected {
		detected = append(detected, entry.Name)
	}
	for _, want := range []string{"nvim", "go", "gopls"} {
		if !containsString(detected, want) {
			t.Fatalf("detected section %v missing %q", detected, want)
		}
	}
	notDetected := dependencyNotes(report.NeovimDependencies.NotDetected)
	if len(notDetected) != 2 || notDetected["sqls"] != "Mason first startup" || notDetected["shellcheck"] != "optional" {
		t.Fatalf("not-detected section = %#v, want sqls pending Mason and shellcheck optional", report.NeovimDependencies.NotDetected)
	}
	for _, entry := range report.NeovimDependencies.NotDetected {
		if entry.Name == "gopls" || entry.Name == "nvim" {
			t.Fatalf("detected dependency %q leaked into not-detected section", entry.Name)
		}
	}
	buckets := report.NeovimDependencyBuckets
	if len(buckets.Mason) != 1 || buckets.Mason[0].Name != "sqls" {
		t.Fatalf("Mason bucket = %#v, want sqls", buckets.Mason)
	}
	if len(buckets.Installable) != 1 || buckets.Installable[0].Name != "shellcheck" {
		t.Fatalf("installable bucket = %#v, want shellcheck", buckets.Installable)
	}
	if len(buckets.Manual) != 1 || buckets.Manual[0].Name != "ty" {
		t.Fatalf("manual bucket = %#v, want ty", buckets.Manual)
	}
	if !reportHasDetails(report, StatusPending, "Mason 2, installable 1, manual 1") {
		t.Fatalf("summary should include three-bucket counts: %#v", report.Items)
	}
}

func TestParseDependencyKey(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name string
		line string
		want string
	}{
		{"parenthesized executable", "missing  Ghostty.app (/Applications/Ghostty.app) [required]", "/applications/ghostty.app"},
		{"parenthesized font", "ok       IosevkaTerm NF (IosevkaTerm NF)", "iosevkaterm nf"},
		{"no parentheses", "missing  zoxide [required]", "zoxide"},
		{"uppercase name without parentheses", "ok       Ghostty.app", "ghostty.app"},
		{"empty", "Summary: 2 checked", ""},
	}
	for _, tt := range tests {
		tt := tt
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()
			if got := parseDependencyKey(tt.line); got != tt.want {
				t.Fatalf("parseDependencyKey(%q) = %q, want %q", tt.line, got, tt.want)
			}
		})
	}
}

func TestBuildReportReconcilesPreInstallMissingWithPostInstallConfirmation(t *testing.T) {
	t.Parallel()

	plan, err := BuildPlan(FlowInstall, []ModuleID{ModuleGhostty, ModuleBrowsers}, "../../..")
	if err != nil {
		t.Fatalf("BuildPlan() error = %v", err)
	}
	results := map[string]runner.Result{
		"ghostty-validate": {
			Stdout: "missing  Ghostty.app (/Applications/Ghostty.app) [required]\n" +
				"missing  IosevkaTerm NF (IosevkaTerm NF) [required]\n",
			ExitCode: 1,
		},
		"ghostty-bootstrap-install": {
			Stdout:   "run      brew install --cask ghostty\nrun      brew install --cask font-iosevka-term-nerd-font\n",
			ExitCode: 0,
		},
		"ghostty-validate-post-install": {
			Stdout: "ok       Ghostty.app (/Applications/Ghostty.app)\n" +
				"ok       IosevkaTerm NF (IosevkaTerm NF)\n",
			ExitCode: 0,
		},
		"browsers-validate": {
			Stdout:   "missing  Google Chrome (/Applications/Google Chrome.app) [required]\n",
			ExitCode: 1,
		},
		"browsers-bootstrap-install": {
			Stdout:   "run      brew install --cask google-chrome\n",
			ExitCode: 0,
		},
		"browsers-validate-post-install": {
			Stdout:   "ok       Google Chrome (/Applications/Google Chrome.app)\n",
			ExitCode: 0,
		},
		"ghostty-link-dry-run":      {Stdout: "State: missing\n", ExitCode: 0},
		"ghostty-link-backup-apply": {Stdout: "skip     no conflicting config\n", ExitCode: 0},
	}

	report := BuildReport(plan, results)

	if report.Totals.Failed != 0 || report.ExitCode != ExitSuccess {
		t.Fatalf("totals=%#v exit=%d, want zero failures and success", report.Totals, report.ExitCode)
	}
	if reportHasStatus(report, StatusMissing) {
		t.Fatalf("resolved pre-install missing items must not appear as StatusMissing: %#v", report.Items)
	}
	resolved := 0
	for _, item := range report.Items {
		if item.Status == StatusUnchanged && item.Message == "Resolved after installation" {
			if !item.ConfirmedByLaterValidation {
				t.Fatalf("resolved item should set ConfirmedByLaterValidation: %#v", item)
			}
			resolved++
		}
	}
	if resolved != 3 {
		t.Fatalf("resolved items = %d, want 3: %#v", resolved, report.Items)
	}
	if !strings.Contains(report.RawLogs["ghostty-validate"].Stdout, "IosevkaTerm NF") ||
		!strings.Contains(report.RawLogs["ghostty-validate-post-install"].Stdout, "Ghostty.app") {
		t.Fatalf("raw logs must remain intact after reconciliation: %#v", report.RawLogs)
	}
}

func TestBuildReportKeepsMissingWithoutPostInstallConfirmation(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name        string
		flow        Flow
		steps       []Action
		results     map[string]runner.Result
		wantFailed  int
		wantMessage string
	}{
		{
			name: "install run without post-install ok",
			flow: FlowInstall,
			steps: []Action{
				{ID: "pre", ModuleID: ModuleGhostty, Kind: StepValidate, Phase: PhasePreInstall, Classification: ActionAutomatic},
				{ID: "install", ModuleID: ModuleGhostty, Kind: StepInstall, Phase: PhaseInstall, Classification: ActionConfirmationRequired},
			},
			results: map[string]runner.Result{
				"pre":     {Stdout: "missing  Ghostty.app (/Applications/Ghostty.app) [required]\n", ExitCode: 1},
				"install": {Stdout: "run      brew install --cask ghostty\n", ExitCode: 0},
			},
			wantFailed:  1,
			wantMessage: "Required item missing",
		},
		{
			name: "dry-run skip is not confirmation",
			flow: FlowInstall,
			steps: []Action{
				{ID: "pre", ModuleID: ModuleGhostty, Kind: StepValidate, Phase: PhasePreInstall, Classification: ActionAutomatic},
				{ID: "preview", ModuleID: ModuleGhostty, Kind: StepDryRun, Phase: PhasePreInstall, Classification: ActionDryRunReportOnly},
				{ID: "post", ModuleID: ModuleGhostty, Kind: StepValidate, Phase: PhasePostInstall, Classification: ActionAutomatic},
			},
			results: map[string]runner.Result{
				"pre":     {Stdout: "missing  Ghostty.app (/Applications/Ghostty.app) [required]\n", ExitCode: 1},
				"preview": {Stdout: "skip     Ghostty.app (/Applications/Ghostty.app)\n", ExitCode: 0},
				"post":    {Stdout: "ok       IosevkaTerm NF (IosevkaTerm NF)\n", ExitCode: 0},
			},
			wantFailed:  1,
			wantMessage: "Required item missing",
		},
		{
			name: "post-install ok from another module does not confirm",
			flow: FlowSync,
			steps: []Action{
				{ID: "pre", ModuleID: ModuleGhostty, Kind: StepValidate, Phase: PhasePreInstall, Classification: ActionAutomatic},
				{ID: "post", ModuleID: ModuleBrowsers, Kind: StepValidate, Phase: PhasePostInstall, Classification: ActionAutomatic},
			},
			results: map[string]runner.Result{
				"pre":  {Stdout: "missing  Ghostty.app (/Applications/Ghostty.app) [required]\n", ExitCode: 1},
				"post": {Stdout: "ok       Ghostty.app (/Applications/Ghostty.app)\n", ExitCode: 0},
			},
			wantFailed:  1,
			wantMessage: "Required item missing",
		},
		{
			name: "upgrade flow without post-install validation keeps warning",
			flow: FlowUpgrade,
			steps: []Action{
				{ID: "pre", ModuleID: ModuleGhostty, Kind: StepValidate, Phase: PhasePreInstall, Classification: ActionAutomatic},
			},
			results: map[string]runner.Result{
				"pre": {Stdout: "missing  Ghostty.app (/Applications/Ghostty.app) [required]\n", ExitCode: 1},
			},
			wantFailed:  1,
			wantMessage: "Required item missing",
		},
	}

	for _, tt := range tests {
		tt := tt
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()
			report := BuildReport(Plan{Flow: tt.flow, Steps: tt.steps}, tt.results)
			if report.Totals.Failed != tt.wantFailed || report.ExitCode != ExitFailure {
				t.Fatalf("totals=%#v exit=%d, want %d failures and failure exit", report.Totals, report.ExitCode, tt.wantFailed)
			}
			if !reportHasStatusWithMessage(report, StatusMissing, tt.wantMessage) {
				t.Fatalf("expected unresolved missing item with message %q: %#v", tt.wantMessage, report.Items)
			}
		})
	}
}

func TestBuildReportReconcilesSyncAndUpgradeFlowsWithPostInstallValidation(t *testing.T) {
	t.Parallel()

	for _, flow := range []Flow{FlowSync, FlowUpgrade} {
		flow := flow
		t.Run(string(flow), func(t *testing.T) {
			t.Parallel()
			plan := Plan{Flow: flow, Steps: []Action{
				{ID: "pre", ModuleID: ModuleZsh, Kind: StepValidate, Phase: PhasePreInstall, Classification: ActionAutomatic},
				{ID: "post", ModuleID: ModuleZsh, Kind: StepValidate, Phase: PhasePostInstall, Classification: ActionAutomatic},
			}}
			results := map[string]runner.Result{
				"pre":  {Stdout: "missing  atuin (atuin) [required]\n", ExitCode: 1},
				"post": {Stdout: "ok       atuin (atuin)\n", ExitCode: 0},
			}
			report := BuildReport(plan, results)
			if report.Totals.Failed != 0 || report.ExitCode != ExitSuccess {
				t.Fatalf("totals=%#v exit=%d, want reconciliation for flow %q", report.Totals, report.ExitCode, flow)
			}
			if !reportHasStatusWithMessage(report, StatusUnchanged, "Resolved after installation") {
				t.Fatalf("missing resolved item in %#v", report.Items)
			}
		})
	}
}

func reportHasStatusWithMessage(report Report, status ActionStatus, message string) bool {
	for _, item := range report.Items {
		if item.Status == status && item.Message == message {
			return true
		}
	}
	return false
}

func dependencyNotes(entries []DependencyEntry) map[string]string {
	out := make(map[string]string, len(entries))
	for _, entry := range entries {
		out[entry.Name] = entry.Note
	}
	return out
}

func reportItemsForStep(report Report, stepID string) []ReportItem {
	var out []ReportItem
	for _, item := range report.Items {
		if item.StepID == stepID {
			out = append(out, item)
		}
	}
	return out
}

func containsString(values []string, want string) bool {
	for _, value := range values {
		if value == want {
			return true
		}
	}
	return false
}

func reportHasStatus(report Report, status ActionStatus) bool {
	for _, item := range report.Items {
		if item.Status == status {
			return true
		}
	}
	return false
}

func reportHasDetails(report Report, status ActionStatus, detail string) bool {
	for _, item := range report.Items {
		if item.Status == status && strings.Contains(item.Details, detail) {
			return true
		}
	}
	return false
}
