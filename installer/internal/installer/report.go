package installer

import (
	"fmt"
	"sort"
	"strings"
	"time"

	"github.com/aogallo/dotfiles/installer/internal/runner"
)

// ExitCode describes process exit status for installer outcomes.
type ExitCode int

const (
	ExitSuccess ExitCode = 0
	ExitFailure ExitCode = 1
)

// Report describes the outcome of an installer run.
type Report struct {
	Flow                    Flow
	Items                   []ReportItem
	Totals                  ReportTotals
	NeovimDependencies      NeovimDependencySummary
	NeovimDependencyBuckets NeovimDependencyBuckets
	Backups                 []BackupRecord
	ManualNextSteps         []ManualNextStep
	RawLogs                 map[string]RawLog
	ExitCode                ExitCode
}

// DependencyEntry is one compact dependency in a Neovim first-startup section.
type DependencyEntry struct {
	Name string
	Note string
}

// NeovimDependencyBuckets groups actionable Neovim dependencies by how they
// are provisioned: Mason on first interactive startup, installer-installable
// system tools, and manual/external items outside installer automation.
type NeovimDependencyBuckets struct {
	Mason       []DependencyEntry
	Installable []DependencyEntry
	Manual      []DependencyEntry
}

func (b *NeovimDependencyBuckets) merge(other neovimDependencyResult) {
	detected := map[string]bool{}
	for _, item := range other.Detected {
		detected[item.Name] = true
	}
	add := func(target *[]DependencyEntry, entries []DependencyEntry) {
		seen := map[string]bool{}
		kept := (*target)[:0]
		for _, item := range *target {
			if !detected[item.Name] && !seen[item.Name] {
				seen[item.Name] = true
				kept = append(kept, item)
			}
		}
		for _, item := range entries {
			if !detected[item.Name] && !seen[item.Name] {
				seen[item.Name] = true
				kept = append(kept, item)
			}
		}
		sort.Slice(kept, func(i, j int) bool { return kept[i].Name < kept[j].Name })
		*target = kept
	}
	add(&b.Mason, other.Buckets.Mason)
	add(&b.Installable, other.Buckets.Installable)
	add(&b.Manual, other.Buckets.Manual)
}

// NeovimDependencySummary splits Neovim dependency checks into two sections:
// what was already detected on this machine and what was not. Neovim validates
// and installs Mason-backed packages on its first interactive startup, so the
// installer summarizes those results instead of printing one log line per item.
type NeovimDependencySummary struct {
	Detected    []DependencyEntry
	NotDetected []DependencyEntry
}

// ActionResult is one normalized result line extracted from a planned action.
type ActionResult struct {
	StepID                     string
	ModuleID                   ModuleID
	Status                     ActionStatus
	Message                    string
	Details                    string
	DependencyName             string
	DependencyKey              string
	Phase                      ActionPhase
	ConfirmedByLaterValidation bool
}

func (r ActionResult) reportItem() ReportItem {
	return ReportItem{
		ModuleID:                   r.ModuleID,
		StepID:                     r.StepID,
		Status:                     r.Status,
		Message:                    r.Message,
		Details:                    r.Details,
		DependencyName:             r.DependencyName,
		DependencyKey:              r.DependencyKey,
		Phase:                      r.Phase,
		ConfirmedByLaterValidation: r.ConfirmedByLaterValidation,
	}
}

// ReportItem is one normalized result line in the final report.
type ReportItem struct {
	ModuleID                   ModuleID
	StepID                     string
	Status                     ActionStatus
	Message                    string
	Details                    string
	DependencyName             string
	DependencyKey              string
	Phase                      ActionPhase
	ConfirmedByLaterValidation bool
}

// ReportTotals groups status counts for quick rendering.
type ReportTotals struct {
	Changed     int
	Unchanged   int
	Skipped     int
	Failed      int
	Pending     int
	Cancelled   int
	Backup      int
	Manual      int
	NeedsReview int
}

// BackupRecord describes a recoverable user-owned config backup.
type BackupRecord struct {
	ModuleID        ModuleID
	SourceTarget    string
	BackupPath      string
	CreatedByStepID string
	CreatedAt       time.Time
	RestoreGuidance string
}

// ManualNextStep describes guidance that remains outside installer automation.
type ManualNextStep struct {
	ModuleID ModuleID
	StepID   string
	Message  string
	Details  string
}

// RawLog preserves command output for troubleshooting.
type RawLog struct {
	Stdout string
	Stderr string
}

// NewReport creates a report with initialized collections.
func NewReport(flow Flow) Report {
	return Report{Flow: flow, RawLogs: map[string]RawLog{}, ExitCode: ExitSuccess}
}

// BuildReport normalizes planned steps and command output into a final report.
func BuildReport(plan Plan, results map[string]runner.Result) Report {
	report := NewReport(plan.Flow)
	var collected []ReportItem
	add := func(item ReportItem) {
		collected = append(collected, item)
	}

	for _, step := range plan.Steps {
		result, hasResult := results[step.ID]
		if hasResult {
			report.RawLogs[step.ID] = RawLog{Stdout: result.Stdout, Stderr: result.Stderr}
		}

		if step.Classification == ActionManualOnly {
			add(ReportItem{ModuleID: step.ModuleID, StepID: step.ID, Status: StatusManual, Message: step.Description, Details: "Manual-only; no command was executed.", Phase: step.Phase})
			report.ManualNextSteps = append(report.ManualNextSteps, ManualNextStep{ModuleID: step.ModuleID, StepID: step.ID, Message: step.Description})
			continue
		}

		if hasResult && IsNeovimDependencyStep(step) {
			summary := parseNeovimDependencies(result)
			report.NeovimDependencies.merge(summary)
			report.NeovimDependencyBuckets.merge(summary)
			// Neovim steps emit one summary item; their output is not decomposed
			// for dependency-key reconciliation.
			add(summary.neovimReportItem(step))
			if len(summary.ManualLines) > 0 {
				report.ManualNextSteps = append(report.ManualNextSteps, ManualNextStep{
					ModuleID: step.ModuleID,
					StepID:   step.ID,
					Message:  "Review manual Neovim dependency actions (details preserved in the raw log).",
				})
			}
			continue
		}

		if !hasResult {
			if step.Classification == ActionDryRunReportOnly {
				add(ReportItem{ModuleID: step.ModuleID, StepID: step.ID, Status: StatusSkipped, Message: step.Description, Details: "Preview/report step was not executed in this report.", Phase: step.Phase})
				continue
			}
			if step.HasCommand() || step.RequiresConfirmation() {
				add(ReportItem{ModuleID: step.ModuleID, StepID: step.ID, Status: StatusCancelled, Message: step.Description, Details: "Planned step did not complete. Rerun the installer from a terminal to continue.", Phase: step.Phase})
			}
			continue
		}

		for _, resultItem := range normalizeResult(step, result) {
			item := resultItem.reportItem()
			add(item)
			if item.Status == StatusBackedUp {
				sourceTarget := backupSourceTarget(step.ModuleID)
				report.Backups = append(report.Backups, BackupRecord{ModuleID: step.ModuleID, SourceTarget: sourceTarget, BackupPath: item.Details, CreatedByStepID: step.ID, RestoreGuidance: restoreGuidance(item.Details, sourceTarget)})
			}
			if item.Status == StatusManual {
				report.ManualNextSteps = append(report.ManualNextSteps, ManualNextStep{ModuleID: step.ModuleID, StepID: step.ID, Message: item.Message, Details: item.Details})
			}
		}
	}

	reconcileReportItems(collected)
	for _, item := range collected {
		report.addItem(item)
	}
	if report.Totals.Failed > 0 || report.Totals.Cancelled > 0 {
		report.ExitCode = ExitFailure
	}
	return report
}

type dependencyIdentity struct {
	moduleID ModuleID
	key      string
}

// parseDependencyKey derives the normalized dependency key from a validation or
// dry-run output line: the lowercased executable inside parentheses, or else the
// lowercased first token of the visible name after the status word.
func parseDependencyKey(line string) string {
	line = strings.TrimSpace(line)
	for _, prefix := range []string{"Summary:", "Categories:", "Mode:", "Manifest:", "Mason bin:", "Include optional:", "Config:", "Active config:", "Source:", "Target:", "State:"} {
		if strings.HasPrefix(line, prefix) {
			return ""
		}
	}
	fields := strings.Fields(line)
	if len(fields) < 2 {
		return ""
	}
	rest := strings.TrimSpace(strings.TrimPrefix(line, fields[0]))
	if start := strings.Index(rest, " ("); start >= 0 {
		tail := rest[start+2:]
		if end := strings.IndexByte(tail, ')'); end > 0 {
			return strings.ToLower(strings.TrimSpace(tail[:end]))
		}
	}
	tokens := strings.Fields(rest)
	if len(tokens) == 0 {
		return ""
	}
	return strings.ToLower(tokens[0])
}

func dependencyDisplayName(line string) string {
	line = strings.TrimSpace(line)
	fields := strings.Fields(line)
	if len(fields) < 2 {
		return ""
	}
	rest := strings.TrimSpace(strings.TrimPrefix(line, fields[0]))
	if idx := strings.Index(rest, " ("); idx >= 0 {
		return strings.TrimSpace(rest[:idx])
	}
	if idx := strings.IndexByte(rest, '['); idx >= 0 {
		return strings.TrimSpace(rest[:idx])
	}
	tokens := strings.Fields(rest)
	if len(tokens) == 0 {
		return ""
	}
	return tokens[0]
}

// reconcileReportItems resolves pre-install missing warnings when a post-install
// validation confirms the same dependency for the same module. Installation
// "run" lines, dry-run skips, and summarized Neovim steps never count as proof.
func reconcileReportItems(items []ReportItem) {
	confirmed := map[dependencyIdentity]bool{}
	for _, item := range items {
		if item.Status == StatusUnchanged && item.Phase == PhasePostInstall && item.DependencyKey != "" {
			confirmed[dependencyIdentity{moduleID: item.ModuleID, key: item.DependencyKey}] = true
		}
	}
	if len(confirmed) == 0 {
		return
	}
	for i := range items {
		item := &items[i]
		if item.Status != StatusMissing || item.Phase != PhasePreInstall || item.DependencyKey == "" {
			continue
		}
		if confirmed[dependencyIdentity{moduleID: item.ModuleID, key: item.DependencyKey}] {
			item.Status = StatusUnchanged
			item.Message = "Resolved after installation"
			item.ConfirmedByLaterValidation = true
		}
	}
}

func backupSourceTarget(moduleID ModuleID) string {
	switch moduleID {
	case ModuleNeovim:
		return "~/.config/nvim"
	case ModuleGhostty:
		return "~/Library/Application Support/com.mitchellh.ghostty/config.ghostty"
	default:
		return "the original local config path"
	}
}

func restoreGuidance(backupPath, sourceTarget string) string {
	if strings.TrimSpace(backupPath) == "" {
		return "Restore manually by moving the backup back to the original target after reviewing the current file."
	}
	return "To restore, review the current file, then move " + backupPath + " back to " + sourceTarget + "."
}

// IsNeovimDependencyStep reports whether a step inspects nvim/dependencies.tsv
// through an approved Neovim dependency script.
func IsNeovimDependencyStep(step Action) bool {
	if len(step.Command) == 0 {
		return false
	}
	switch step.Command[0] {
	case "setup/validate-nvim-deps.sh", "setup/bootstrap-nvim-deps.sh":
		return true
	default:
		return false
	}
}

type neovimDependencyResult struct {
	Detected     []DependencyEntry
	NotDetected  []DependencyEntry
	Buckets      NeovimDependencyBuckets
	ManualLines  []string
	Status       ActionStatus
	PendingMason int
	Optional     int
	Missing      int
	Failed       bool
	RanCommands  bool
	DryRun       bool
	exitCode     int
	output       string
}

// SummarizeNeovimDependencies collapses a Neovim dependency script result into
// one concise progress/report item instead of one line per dependency.
func SummarizeNeovimDependencies(step Action, result runner.Result) ReportItem {
	summary := parseNeovimDependencies(result)
	return summary.neovimReportItem(step)
}

func (s *neovimDependencyResult) neovimReportItem(step Action) ReportItem {
	status := s.Status
	if s.exitCode != 0 || s.Failed {
		status = StatusFailed
	} else if s.Missing > 0 {
		status = StatusMissing
	} else if s.Status == StatusPending {
		status = StatusPending
	} else if len(s.ManualLines) > 0 {
		status = StatusManual
	}

	details := fmt.Sprintf("%d detected, %d not detected", len(s.Detected), len(s.NotDetected))
	details += fmt.Sprintf(" · Mason %d, installable %d, manual %d", len(s.Buckets.Mason), len(s.Buckets.Installable), len(s.Buckets.Manual))
	if s.PendingMason > 0 {
		details += fmt.Sprintf(" · %d pending Mason first interactive Neovim startup", s.PendingMason)
	}
	if s.Optional > 0 {
		details += fmt.Sprintf(" · %d optional", s.Optional)
	}
	if s.Missing > 0 {
		details += fmt.Sprintf(" · %d missing required", s.Missing)
	}
	if status == StatusFailed {
		if s.output != "" {
			details += " · " + truncateDetail(s.output, 240)
		} else {
			details += " · Command failed without output. Review the failed step and rerun the installer from a terminal after resolving the issue."
		}
	}
	return ReportItem{ModuleID: step.ModuleID, StepID: step.ID, Status: status, Message: step.Description, Details: details}
}

func truncateDetail(value string, max int) string {
	value = strings.TrimSpace(strings.ReplaceAll(value, "\n", "; "))
	if len(value) <= max {
		return value
	}
	return value[:max] + "…"
}

func (s *NeovimDependencySummary) merge(other neovimDependencyResult) {
	detected := map[string]DependencyEntry{}
	for _, item := range s.Detected {
		detected[item.Name] = item
	}
	notDetected := map[string]DependencyEntry{}
	for _, item := range s.NotDetected {
		notDetected[item.Name] = item
	}
	for _, item := range other.Detected {
		detected[item.Name] = item
		delete(notDetected, item.Name)
	}
	for _, item := range other.NotDetected {
		if _, ok := detected[item.Name]; ok {
			continue
		}
		prior, exists := notDetected[item.Name]
		if !exists || dependencyNotePriority(item.Note) > dependencyNotePriority(prior.Note) {
			notDetected[item.Name] = item
		}
	}
	s.Detected = orderedEntries(detected)
	s.NotDetected = orderedEntries(notDetected)
}

func dependencyNotePriority(note string) int {
	switch {
	case note == "missing required":
		return 3
	case strings.HasPrefix(note, "Mason"):
		return 2
	case note == "optional":
		return 1
	default:
		return 0
	}
}

func orderedEntries(entries map[string]DependencyEntry) []DependencyEntry {
	if len(entries) == 0 {
		return nil
	}
	names := make([]string, 0, len(entries))
	for name := range entries {
		names = append(names, name)
	}
	sort.Strings(names)
	out := make([]DependencyEntry, 0, len(names))
	for _, name := range names {
		out = append(out, entries[name])
	}
	return out
}

func parseNeovimDependencies(result runner.Result) neovimDependencyResult {
	parsed := neovimDependencyResult{
		Status:   StatusUnchanged,
		exitCode: result.ExitCode,
		output:   strings.TrimSpace(result.Stdout + "\n" + result.Stderr),
	}
	detected := map[string]DependencyEntry{}
	notDetected := map[string]DependencyEntry{}
	categories := map[string]DependencyCategory{}

	output := strings.TrimSpace(result.Stdout + "\n" + result.Stderr)
	for _, raw := range strings.Split(output, "\n") {
		line := strings.TrimSpace(raw)
		if line == "" || strings.HasPrefix(raw, " ") || strings.HasPrefix(raw, "\t") {
			continue
		}
		switch {
		case strings.HasPrefix(line, "Summary:") || strings.HasPrefix(line, "Categories:") || strings.HasPrefix(line, "Mode:") || strings.HasPrefix(line, "Manifest:") || strings.HasPrefix(line, "Mason bin:") || strings.HasPrefix(line, "Include optional:"):
			continue
		case strings.HasPrefix(line, "ok"):
			name := compactDependencyName(strings.TrimSpace(strings.TrimPrefix(line, "ok")))
			if name != "" {
				detected[name] = DependencyEntry{Name: name}
				delete(notDetected, name)
				delete(categories, name)
			}
		case strings.HasPrefix(line, "pending"):
			name := compactDependencyName(strings.TrimSpace(strings.TrimPrefix(line, "pending")))
			if name == "" {
				continue
			}
			note, category := "pending", classifyDependencyLine(line)
			if category == DependencyCategoryMason {
				note = "Mason first startup"
				parsed.PendingMason++
				if parsed.Status == StatusUnchanged || parsed.Status == StatusSkipped {
					parsed.Status = StatusPending
				}
			} else if strings.Contains(line, "required") {
				note = "required pending"
				if parsed.Status == StatusUnchanged || parsed.Status == StatusSkipped {
					parsed.Status = StatusPending
				}
			}
			notDetected[name] = DependencyEntry{Name: name, Note: note}
			categories[name] = category
		case strings.HasPrefix(line, "missing"):
			name := compactDependencyName(strings.TrimSpace(strings.TrimPrefix(line, "missing")))
			if name != "" {
				notDetected[name] = DependencyEntry{Name: name, Note: "missing required"}
				categories[name] = classifyDependencyLine(line)
				parsed.Missing++
			}
		case strings.HasPrefix(line, "optional"):
			name := compactDependencyName(strings.TrimSpace(strings.TrimPrefix(line, "optional")))
			if name != "" {
				notDetected[name] = DependencyEntry{Name: name, Note: "optional"}
				categories[name] = classifyDependencyLine(line)
				parsed.Optional++
			}
		case strings.HasPrefix(line, "skip"):
			name := compactDependencyName(strings.TrimSpace(strings.TrimPrefix(line, "skip")))
			if name != "" {
				if _, exists := notDetected[name]; !exists {
					notDetected[name] = DependencyEntry{Name: name, Note: "optional"}
					categories[name] = classifyDependencyLine(line)
					parsed.Optional++
				}
				if parsed.Status == StatusUnchanged {
					parsed.Status = StatusSkipped
				}
			}
		case strings.HasPrefix(line, "failed"):
			parsed.Failed = true
		case strings.HasPrefix(line, "run") || strings.HasPrefix(line, "dry-run"):
			if strings.HasPrefix(line, "run") {
				parsed.RanCommands = true
			} else {
				parsed.DryRun = true
			}
		case strings.HasPrefix(line, "manual") || strings.HasPrefix(line, "external"):
			parsed.ManualLines = append(parsed.ManualLines, line)
			name := compactDependencyName(strings.TrimSpace(strings.TrimPrefix(line, "manual")))
			if name != "" {
				parsed.Buckets.Manual = append(parsed.Buckets.Manual, DependencyEntry{Name: name, Note: manualDependencyNote(line)})
			}
		}
	}

	parsed.Detected = orderedEntries(detected)
	parsed.NotDetected = orderedEntries(notDetected)
	for _, entry := range parsed.NotDetected {
		if entry.Note == "Mason first startup" {
			parsed.Buckets.Mason = append(parsed.Buckets.Mason, entry)
			continue
		}
		switch categories[entry.Name] {
		case DependencyCategoryMason:
			parsed.Buckets.Mason = append(parsed.Buckets.Mason, entry)
		case DependencyCategoryManual:
			parsed.Buckets.Manual = append(parsed.Buckets.Manual, entry)
		default:
			parsed.Buckets.Installable = append(parsed.Buckets.Installable, entry)
		}
	}
	parsed.Buckets.Mason = orderedEntries(bucketMap(parsed.Buckets.Mason))
	parsed.Buckets.Installable = orderedEntries(bucketMap(parsed.Buckets.Installable))
	parsed.Buckets.Manual = orderedEntries(bucketMap(parsed.Buckets.Manual))
	if parsed.RanCommands {
		parsed.Status = StatusChanged
	} else if parsed.DryRun && parsed.Status == StatusUnchanged {
		parsed.Status = StatusSkipped
	}
	return parsed
}

func classifyDependencyLine(line string) DependencyCategory {
	lower := strings.ToLower(line)
	switch {
	case strings.Contains(lower, "[mason"):
		return categoryForDependency("mason", "")
	case strings.Contains(lower, "[manual"), strings.Contains(lower, "manual/external"):
		return categoryForDependency("manual", "")
	default:
		return categoryForDependency("homebrew", "brew install")
	}
}

func manualDependencyNote(line string) string {
	if idx := strings.Index(line, "] "); idx >= 0 {
		return strings.TrimSpace(line[idx+2:])
	}
	return "manual action needed"
}

func bucketMap(entries []DependencyEntry) map[string]DependencyEntry {
	out := make(map[string]DependencyEntry, len(entries))
	for _, entry := range entries {
		if prior, exists := out[entry.Name]; !exists || len(entry.Note) > len(prior.Note) {
			out[entry.Name] = entry
		}
	}
	return out
}

// compactDependencyName extracts the executable token from "Name (executable)"
// so the two sections stay readable instead of turning into raw log lines.
func compactDependencyName(value string) string {
	if start := strings.Index(value, " ("); start >= 0 {
		rest := value[start+2:]
		if end := strings.IndexByte(rest, ')'); end > 0 {
			return strings.TrimSpace(rest[:end])
		}
	}
	if idx := strings.IndexByte(value, ' '); idx > 0 {
		return strings.TrimSpace(value[:idx])
	}
	return value
}

func normalizeResult(step Action, result runner.Result) []ActionResult {
	var items []ActionResult
	newItem := func(status ActionStatus, message, line string) ActionResult {
		return ActionResult{
			ModuleID:       step.ModuleID,
			StepID:         step.ID,
			Status:         status,
			Message:        message,
			Details:        line,
			DependencyName: dependencyDisplayName(line),
			DependencyKey:  parseDependencyKey(line),
			Phase:          step.Phase,
		}
	}
	output := strings.TrimSpace(result.Stdout + "\n" + result.Stderr)
	for _, line := range strings.Split(output, "\n") {
		line = strings.TrimSpace(line)
		switch {
		case line == "" || strings.HasPrefix(line, "Summary:") || strings.HasPrefix(line, "Mode:") || strings.HasPrefix(line, "Manifest:") || strings.HasPrefix(line, "Mason bin:") || strings.HasPrefix(line, "Config:") || strings.HasPrefix(line, "Active config:") || strings.HasPrefix(line, "Source:") || strings.HasPrefix(line, "Target:") || strings.HasPrefix(line, "State:"):
			continue
		case strings.HasPrefix(line, "backup"):
			items = append(items, newItem(StatusBackedUp, "Backup created", strings.TrimSpace(strings.TrimPrefix(line, "backup"))))
		case strings.HasPrefix(line, "pending"):
			items = append(items, newItem(StatusPending, "Pending Neovim first startup", line))
		case strings.HasPrefix(line, "failed"):
			items = append(items, newItem(StatusFailed, "Failed", line))
		case strings.Contains(line, "[required]") || strings.Contains(line, "required missing"):
			items = append(items, newItem(StatusMissing, "Required item missing", line))
		case strings.Contains(line, "optional") || strings.Contains(line, "AWS") || strings.Contains(line, "external"):
			items = append(items, newItem(StatusOptional, "Optional item", line))
		case strings.HasPrefix(line, "manual"):
			items = append(items, newItem(StatusManual, "Manual next step", line))
		case strings.Contains(line, "unmanaged") || strings.Contains(line, "conflict"):
			items = append(items, newItem(StatusUnmanaged, "Unmanaged target detected", line))
		case strings.Contains(line, "repo-managed") || strings.Contains(line, "already links"):
			items = append(items, newItem(StatusManaged, "Managed target", line))
		case strings.HasPrefix(line, "ok"):
			items = append(items, newItem(StatusUnchanged, "Validation passed", line))
		case strings.HasPrefix(line, "skip"):
			items = append(items, newItem(StatusSkipped, "Skipped", line))
		case strings.Contains(line, "removed"):
			items = append(items, newItem(StatusRemoved, "Removed", line))
		case strings.HasPrefix(line, "run") || strings.Contains(line, "created"):
			items = append(items, newItem(StatusChanged, "Changed", line))
		}
	}

	if result.ExitCode != 0 {
		hasFailure := false
		for _, item := range items {
			if item.Status == StatusFailed || item.Status == StatusMissing || item.Status == StatusUnmanaged {
				hasFailure = true
				break
			}
		}
		if !hasFailure {
			details := output
			if details == "" {
				details = "Command failed without output. Review the failed step and rerun the installer from a terminal after resolving the issue."
			}
			items = append(items, ActionResult{ModuleID: step.ModuleID, StepID: step.ID, Status: StatusFailed, Message: step.Description, Details: details, Phase: step.Phase})
		}
	}

	if len(items) == 0 {
		items = append(items, ActionResult{ModuleID: step.ModuleID, StepID: step.ID, Status: StatusUnchanged, Message: step.Description, Details: output, Phase: step.Phase})
	}
	return items
}

func (r *Report) addItem(item ReportItem) {
	r.Items = append(r.Items, item)
	switch item.Status {
	case StatusChanged, StatusRemoved:
		r.Totals.Changed++
	case StatusUnchanged, StatusManaged:
		r.Totals.Unchanged++
	case StatusSkipped:
		r.Totals.Skipped++
	case StatusFailed, StatusMissing:
		r.Totals.Failed++
	case StatusPending:
		r.Totals.Pending++
	case StatusCancelled:
		r.Totals.Cancelled++
	case StatusBackedUp:
		r.Totals.Backup++
	case StatusManual:
		r.Totals.Manual++
	case StatusUnmanaged:
		r.Totals.NeedsReview++
	}
}
