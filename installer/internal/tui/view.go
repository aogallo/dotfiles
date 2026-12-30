package tui

import (
	"fmt"
	"strings"
	"unicode/utf8"

	"github.com/aogallo/dotfiles/installer/internal/installer"
)

const (
	ansiReset   = "\x1b[0m"
	ansiDim     = "\x1b[2m"
	ansiBold    = "\x1b[1m"
	ansiCyan    = "\x1b[38;2;81;255;234m"
	ansiMint    = "\x1b[38;2;58;242;195m"
	ansiPurple  = "\x1b[38;2;199;125;255m"
	ansiPink    = "\x1b[38;2;255;92;170m"
	ansiPeach   = "\x1b[38;2;255;197;143m"
	ansiText    = "\x1b[38;2;220;225;255m"
	ansiMuted   = "\x1b[38;2;143;149;188m"
	ansiBlue    = "\x1b[38;2;116;199;255m"
	ansiGray    = "\x1b[38;2;108;116;148m"
	ansiBorder  = "\x1b[38;2;199;125;255m"
	ansiSuccess = ansiMint
	ansiWarning = ansiPeach
	ansiFailure = ansiPink
)

const (
	minWidth = 40
)

type viewRegions struct {
	header  string
	content string
	status  string
	footer  string
}

type statusCue struct {
	Label string
	Icon  string
	Color string
}

// View renders the installer TUI.
func (m Model) View() string {
	regions := m.regions()
	return renderLayout(regions, m.contentLines(), m.terminal, m.scroll)
}

// contentLines returns wrapped content lines for the active screen.
func (m Model) contentLines() []string {
	width, _ := contentViewport(m.terminal)
	lines := splitLines(m.contentText())
	if m.screen == ScreenRunning {
		return lines
	}
	return wrapLines(lines, width)
}

func (m Model) regions() viewRegions {
	headerLine := "Safe mode: dry-run preview only. No setup scripts run until you select and confirm an action."
	if m.screen == ScreenRunning || m.screen == ScreenReport {
		headerLine = "Approved actions run sequentially after confirmation."
	}
	return viewRegions{
		header:  styled("dotfiles installer", ansiBold+ansiCyan) + "\n" + styled(headerLine, ansiMuted),
		content: m.contentText(),
		status:  statusForModel(m),
		footer:  footerForScreen(m.screen),
	}
}

func (m Model) contentText() string {
	var b strings.Builder

	switch m.screen {
	case ScreenStartupError:
		b.WriteString("The installer could not start interactively.\n")
		if m.startupError.Reason != "" {
			b.WriteString(fmt.Sprintf("Reason: %s\n", m.startupError.Reason))
		}
		if m.startupError.Details != "" {
			b.WriteString(fmt.Sprintf("Details: %s\n", m.startupError.Details))
		}
		if m.startupError.Command != "" {
			b.WriteString("Run it from a terminal with:\n")
			b.WriteString(fmt.Sprintf("  %s\n", m.startupError.Command))
		}
		b.WriteString("If macOS blocks the file, remove quarantine only for a trusted release asset or use the bootstrap --prefer-binary path documented in installer/README.md.\n")
	case ScreenFlowInfo:
		b.WriteString(fmt.Sprintf("%s: module list\n", m.selectedFlow))
		for i, module := range m.modules {
			marker := " "
			if i == m.cursor {
				marker = ">"
			}
			b.WriteString(fmt.Sprintf("%s %s — %s\n", marker, module.Name, automationLevelLabel(module.AutomationLevel)))
		}
	case ScreenModuleList:
		b.WriteString(fmt.Sprintf("%s: select configurations\n", m.selectedFlow))
		b.WriteString(fmt.Sprintf("Selected: %d of %d\n\n", m.selectedModuleCount(), len(m.modules)))
		for i, module := range m.modules {
			marker := " "
			if i == m.cursor {
				marker = styled("›", ansiPurple+ansiBold)
			}
			checkbox := "[ ]"
			if m.selectedModules[module.ID] {
				checkbox = styled("[x]", ansiMint+ansiBold)
			}
			b.WriteString(fmt.Sprintf("%s %s %-10s — %s\n", marker, checkbox, module.Name, automationLevelLabel(module.AutomationLevel)))
		}
		if m.selectionError != "" {
			b.WriteString("\n" + styled(m.selectionError, ansiFailure) + "\n")
		}
		b.WriteString("\nSpace toggle · a select all · n select none · Enter continue · q back\n")
	case ScreenActionPlan:
		b.WriteString("action plan\n")
		for _, target := range m.plan.ConfigTargets {
			b.WriteString(fmt.Sprintf("- target [%s] %s -> %s\n", configTargetStateLabel(target.State), target.TargetPath, target.SourcePath))
			if target.BackupPath != "" {
				b.WriteString(fmt.Sprintf("  backup planned: %s\n", target.BackupPath))
			}
		}
		for _, step := range m.plan.Steps {
			b.WriteString(fmt.Sprintf("- [%s] %s: %s\n", step.Classification.ClassificationLabel(), step.ModuleID, step.Description))
		}
		if m.plan.RequiresConfirmation {
			b.WriteString("\nConfirmation is required before mutating steps. Press enter to review confirmation.\n")
		} else {
			b.WriteString("\nNo mutating steps are available without additional explicit confirmation. Press enter to show the safe report.\n")
		}
		b.WriteString("Press q to go back.\n")
	case ScreenConfirmation:
		b.WriteString("confirmation\n")
		b.WriteString("Review this before anything changes. Press enter only if you want the installer to continue.\n\n")
		renderConfirmationSummary(&b, m.plan)
		b.WriteString("\nPress enter to confirm and run the approved actions, or q to cancel without changing files.\n")
	case ScreenRunning:
		b.WriteString("running approved actions...\n")
		completed := m.progress.CompletedSteps
		total := m.progress.TotalSteps
		if total == 0 {
			total = len(m.plan.Steps)
		}
		b.WriteString(fmt.Sprintf("Overall progress: %d of %d steps complete\n", completed, total))
		if m.progress.ActiveStepID != "" {
			b.WriteString(fmt.Sprintf("Current step: %d of %d — %s\n", m.progress.CurrentStepIndex, total, m.progress.ActiveDescription))
			b.WriteString(fmt.Sprintf("Status: Working (%s)\n", m.progress.ActiveStepID))
		} else if completed < total {
			b.WriteString("Status: Preparing the next step.\n")
		} else {
			b.WriteString("Status: Finalizing report.\n")
		}
		if len(m.progress.RecentResults) > 0 {
			b.WriteString("Recent results:\n")
			for _, result := range m.progress.RecentResults {
				b.WriteString(fmt.Sprintf("- [%s] %s", statusCell(result.Status), result.Message))
				if result.Details != "" {
					b.WriteString(fmt.Sprintf(" — %s", result.Details))
				}
				b.WriteString("\n")
			}
		}
		if len(m.progress.IncompleteStepIDs) > 0 {
			b.WriteString(fmt.Sprintf("Remaining steps: %d\n", len(m.progress.IncompleteStepIDs)))
		}
		b.WriteString("If a step fails, the final report will show the reason and recovery guidance.\n")
	case ScreenReport:
		b.WriteString("final report\n")
		b.WriteString(fmt.Sprintf("changed=%d unchanged=%d skipped=%d pending=%d needs_review=%d failed=%d not_completed=%d backups=%d manual=%d\n", m.report.Totals.Changed, m.report.Totals.Unchanged, m.report.Totals.Skipped, m.report.Totals.Pending, m.report.Totals.NeedsReview, m.report.Totals.Failed, m.report.Totals.Cancelled, m.report.Totals.Backup, m.report.Totals.Manual))
		if m.failuresOnly {
			b.WriteString(styled("Filter: failures only · press f for all results\n", ansiWarning))
		} else {
			b.WriteString("Press f to show only failed items.\n")
		}
		shown := 0
		for _, item := range m.report.Items {
			if m.failuresOnly && !isFailureStatus(item.Status) {
				continue
			}
			shown++
			b.WriteString(fmt.Sprintf("- [%s] %s", statusCell(item.Status), item.Message))
			if item.Details != "" {
				b.WriteString(fmt.Sprintf(" — %s", item.Details))
			}
			b.WriteString("\n")
		}
		if m.failuresOnly && shown == 0 {
			b.WriteString(styled("- No failed items in this run. Press f to show all results.\n", ansiSuccess))
		}
		if !m.failuresOnly {
			renderDependencySections(&b, m.report.NeovimDependencies, m.report.NeovimDependencyBuckets)
			for _, backup := range m.report.Backups {
				b.WriteString(fmt.Sprintf("backup: %s\n", backup.BackupPath))
				if backup.RestoreGuidance != "" {
					b.WriteString(fmt.Sprintf("restore: %s\n", backup.RestoreGuidance))
				}
			}
			for _, next := range m.report.ManualNextSteps {
				b.WriteString(fmt.Sprintf("manual: %s\n", next.Message))
			}
		}
		b.WriteString("Press enter to return to the main menu, or q to go back.\n")
	case ScreenHelp:
		renderHelp(&b)
	default:
		for i, item := range m.menuItems {
			marker := " "
			if i == m.cursor {
				marker = styled("›", ansiPurple+ansiBold)
			}
			label := item.Label
			if i == m.cursor {
				label = styled(label, ansiBold+ansiPurple)
			}
			b.WriteString(fmt.Sprintf("%s %s\n", marker, label))
		}
	}

	return b.String()
}

func renderDependencySections(b *strings.Builder, summary installer.NeovimDependencySummary, buckets installer.NeovimDependencyBuckets) {
	if len(summary.Detected) == 0 && len(summary.NotDetected) == 0 &&
		len(buckets.Mason) == 0 && len(buckets.Installable) == 0 && len(buckets.Manual) == 0 {
		return
	}
	b.WriteString(styled("Neovim first-startup dependencies:", ansiBold) + "\n")
	b.WriteString(fmt.Sprintf("- %s (%d): %s\n", styled("Already detected", ansiSuccess), len(summary.Detected), formatDependencyEntries(summary.Detected)))
	note := ""
	if len(summary.NotDetected) == 0 {
		note = " — none"
	}
	b.WriteString(fmt.Sprintf("- %s (%d): %s%s\n", styled("Not detected", ansiWarning), len(summary.NotDetected), formatDependencyEntries(summary.NotDetected), note))
	if len(buckets.Mason)+len(buckets.Installable)+len(buckets.Manual) > 0 {
		b.WriteString(fmt.Sprintf("- %s (%d): %s\n", styled("Mason", ansiPurple), len(buckets.Mason), formatDependencyEntries(buckets.Mason)))
		b.WriteString(fmt.Sprintf("- %s (%d): %s\n", styled("Installer-installable", ansiBlue), len(buckets.Installable), formatDependencyEntries(buckets.Installable)))
		b.WriteString(fmt.Sprintf("- %s (%d): %s\n", styled("Manual/external", ansiWarning), len(buckets.Manual), formatDependencyEntries(buckets.Manual)))
	}
}

func formatDependencyEntries(entries []installer.DependencyEntry) string {
	if len(entries) == 0 {
		return ""
	}
	parts := make([]string, 0, len(entries))
	for _, entry := range entries {
		if entry.Note != "" {
			parts = append(parts, entry.Name+" ("+entry.Note+")")
		} else {
			parts = append(parts, entry.Name)
		}
	}
	return strings.Join(parts, ", ")
}

func statusCell(status installer.ActionStatus) string {
	cue := statusCueFor(status)
	label := cue.Label
	if cue.Icon != "" {
		label = cue.Icon + " " + label
	}
	return styled(label, cue.Color)
}

func statusCueFor(status installer.ActionStatus) statusCue {
	switch status {
	case installer.StatusChanged, installer.StatusRemoved:
		return statusCue{Label: status.StatusLabel(), Icon: "◆", Color: ansiWarning}
	case installer.StatusUnchanged, installer.StatusManaged, installer.StatusBackedUp:
		return statusCue{Label: status.StatusLabel(), Icon: "✓", Color: ansiSuccess}
	case installer.StatusFailed, installer.StatusMissing:
		return statusCue{Label: status.StatusLabel(), Icon: "!", Color: ansiFailure}
	case installer.StatusUnmanaged:
		return statusCue{Label: status.StatusLabel(), Icon: "•", Color: ansiWarning}
	case installer.StatusPending:
		return statusCue{Label: status.StatusLabel(), Icon: "…", Color: ansiBlue}
	case installer.StatusCancelled, installer.StatusManual:
		return statusCue{Label: status.StatusLabel(), Icon: "!", Color: ansiWarning}
	case installer.StatusSkipped, installer.StatusOptional:
		return statusCue{Label: status.StatusLabel(), Icon: "•", Color: ansiGray}
	default:
		return statusCue{Label: status.StatusLabel(), Icon: "?", Color: ansiBlue}
	}
}

func isFailureStatus(status installer.ActionStatus) bool {
	switch status {
	case installer.StatusFailed, installer.StatusMissing, installer.StatusCancelled:
		return true
	default:
		return false
	}
}

func renderHelp(b *strings.Builder) {
	b.WriteString(styled("help", ansiBold+ansiPurple) + "\n")
	b.WriteString("Every status keeps a text label. Color and icons are secondary cues.\n\n")
	legend := []struct {
		name        string
		description string
		style       string
	}{
		{name: "Preview", description: "Safe review; no files change before confirmation.", style: ansiBlue},
		{name: "Automatic", description: "The installer can run this when it is safe.", style: ansiMint},
		{name: "Confirmation", description: "A mutating action waits for explicit approval.", style: ansiPeach},
		{name: "Manual action", description: "Automation is unsafe or unreliable; you must do the step.", style: ansiPeach},
		{name: "Skipped", description: "The step was intentionally not executed.", style: ansiGray},
		{name: "Failed", description: "The step did not complete and needs recovery.", style: ansiPink},
		{name: "Backed up", description: "An existing local file was protected before changes.", style: ansiMint},
		{name: "Completed", description: "The step finished or was already up to date.", style: ansiMint},
	}
	for _, item := range legend {
		b.WriteString(fmt.Sprintf("- %s: %s\n", styled(item.name, ansiBold+item.style), item.description))
	}
	b.WriteString("\nNavigation: j/k or ↑/↓ move or scroll · PgUp/PgDn scroll a page · Home/End jump · mouse wheel scroll · f in the final report shows only failed items.\n")
	b.WriteString("Press q or esc to return.\n")
}

func renderConfirmationSummary(b *strings.Builder, plan installer.Plan) {
	writeStepSection(b, "What will change", plan.Steps, func(step installer.Action) bool {
		return step.RequiresConfirmation() && step.Kind != installer.StepBackup
	}, "No non-backup changes are planned.")

	writeStepSection(b, "Automatic backups", plan.Steps, func(step installer.Action) bool {
		return step.Kind == installer.StepBackup
	}, "No existing local config files need automatic backup.")
	b.WriteString("Existing files replaced by backup-capable steps are moved to ~/.dotfiles_backup before linking. Backup paths are kept distinct so an earlier backup is not overwritten.\n")

	writeStepSection(b, "Skipped or preview-only items", plan.Steps, func(step installer.Action) bool {
		return step.Classification == installer.ActionDryRunReportOnly
	}, "No preview-only items are planned.")

	writeStepSection(b, "Manual actions", plan.Steps, func(step installer.Action) bool {
		return step.Classification == installer.ActionManualOnly
	}, "No manual actions are currently planned.")
}

func writeStepSection(b *strings.Builder, title string, steps []installer.Action, include func(installer.Action) bool, empty string) {
	b.WriteString(styled(title+":", ansiBold) + "\n")
	wrote := false
	for _, step := range steps {
		if !include(step) {
			continue
		}
		wrote = true
		b.WriteString(fmt.Sprintf("- %s: %s\n", step.ModuleID, step.Description))
	}
	if !wrote {
		b.WriteString("- " + empty + "\n")
	}
	b.WriteString("\n")
}

func contentViewport(terminal TerminalSession) (int, int) {
	width := terminal.Width
	if width < minWidth {
		width = minWidth
	}
	height := terminal.Height
	if height < 8 {
		height = 8
	}
	return max(1, width-4), max(1, height-8)
}

func renderLayout(regions viewRegions, contentLines []string, terminal TerminalSession, scroll int) string {
	if terminal.Width <= 0 || terminal.Height <= 0 {
		return renderPlainLayout(regions)
	}

	width := terminal.Width
	if width < minWidth {
		width = minWidth
	}
	height := terminal.Height
	if height < 8 {
		height = 8
	}

	innerWidth, contentHeight := contentViewport(terminal)
	start := clampScroll(scroll, len(contentLines), contentHeight)

	var b strings.Builder
	b.WriteString(styled("┌"+strings.Repeat("─", width-2)+"┐", ansiBorder) + "\n")
	writeBoxLines(&b, splitAndFit(regions.header, innerWidth, 2), innerWidth)
	b.WriteString(styled("├"+strings.Repeat("─", width-2)+"┤", ansiBorder) + "\n")
	writeBoxLines(&b, fitLines(contentLines[start:], innerWidth, contentHeight), innerWidth)
	b.WriteString(styled("├"+strings.Repeat("─", width-2)+"┤", ansiBorder) + "\n")
	writeBoxLines(&b, splitAndFit(regions.status, innerWidth, 1), innerWidth)
	writeBoxLines(&b, splitAndFit(regions.footer, innerWidth, 1), innerWidth)
	b.WriteString(styled("└"+strings.Repeat("─", width-2)+"┘", ansiBorder) + "\n")
	return b.String()
}

func clampScroll(scroll, totalLines, viewportHeight int) int {
	if totalLines <= viewportHeight {
		return 0
	}
	return min(max(0, scroll), totalLines-viewportHeight)
}

// wrapLines breaks ANSI-styled lines at the visible column width so long report
// details remain readable instead of being clipped horizontally.
func wrapLines(lines []string, width int) []string {
	if width < 1 {
		width = 1
	}
	var wrapped []string
	for _, line := range lines {
		wrapped = append(wrapped, wrapLine(line, width)...)
	}
	return wrapped
}

type styledRune struct {
	r     rune
	style string
}

func wrapLine(line string, width int) []string {
	var cells []styledRune
	activeStyle := ""
	for len(line) > 0 {
		if strings.HasPrefix(line, "\x1b[") {
			if end := strings.IndexByte(line, 'm'); end >= 0 {
				seq := line[:end+1]
				line = line[end+1:]
				if seq == ansiReset || seq == "\x1b[m" {
					activeStyle = ""
				} else {
					activeStyle += seq
				}
				continue
			}
		}
		r, size := utf8.DecodeRuneInString(line)
		if r == utf8.RuneError && size == 0 {
			break
		}
		cells = append(cells, styledRune{r: r, style: activeStyle})
		line = line[size:]
	}
	if len(cells) == 0 {
		return []string{""}
	}

	var out []string
	for len(cells) > 0 {
		end := min(width, len(cells))
		if end < len(cells) {
			if space := lastSpaceIndex(cells[:end]); space > 0 {
				end = space
			}
		}
		out = append(out, renderStyledRunes(cells[:end]))
		cells = cells[end:]
		for len(cells) > 0 && cells[0].r == ' ' {
			cells = cells[1:]
		}
	}
	if len(out) == 0 {
		return []string{""}
	}
	return out
}

func lastSpaceIndex(cells []styledRune) int {
	for i := len(cells) - 1; i >= 0; i-- {
		if cells[i].r == ' ' {
			return i
		}
	}
	return -1
}

func renderStyledRunes(cells []styledRune) string {
	var b strings.Builder
	active := ""
	for _, cell := range cells {
		if cell.style != active {
			if active != "" {
				b.WriteString(ansiReset)
			}
			b.WriteString(cell.style)
			active = cell.style
		}
		b.WriteRune(cell.r)
	}
	if active != "" {
		b.WriteString(ansiReset)
	}
	return b.String()
}

func renderPlainLayout(regions viewRegions) string {
	var b strings.Builder
	b.WriteString(regions.header)
	b.WriteString("\n\n")
	b.WriteString(regions.content)
	b.WriteString("\n")
	b.WriteString(regions.status)
	b.WriteString("\n")
	b.WriteString(regions.footer)
	b.WriteString("\n")
	return b.String()
}

func splitAndFit(value string, width, maxLines int) []string {
	return fitLines(splitLines(value), width, maxLines)
}

func splitLines(value string) []string {
	value = strings.TrimRight(value, "\n")
	if value == "" {
		return []string{""}
	}
	return strings.Split(value, "\n")
}

func fitLines(lines []string, width, maxLines int) []string {
	if maxLines < 1 {
		maxLines = 1
	}
	fitted := make([]string, 0, maxLines)
	for _, line := range lines {
		if len(fitted) >= maxLines {
			break
		}
		fitted = append(fitted, truncateVisible(line, width))
	}
	for len(fitted) < maxLines {
		fitted = append(fitted, "")
	}
	return fitted
}

func writeBoxLines(b *strings.Builder, lines []string, width int) {
	for _, line := range lines {
		b.WriteString(styled("│", ansiBorder) + " ")
		b.WriteString(line)
		padding := width - visibleLen(line)
		if padding > 0 {
			b.WriteString(strings.Repeat(" ", padding))
		}
		b.WriteString(" " + styled("│", ansiBorder) + "\n")
	}
}

func truncateVisible(value string, width int) string {
	if visibleLen(value) <= width {
		return value
	}
	if width <= 1 {
		return "…"
	}
	plainBudget := width - 1
	var out strings.Builder
	visible := 0
	for len(value) > 0 && visible < plainBudget {
		if strings.HasPrefix(value, "\x1b[") {
			end := strings.IndexByte(value, 'm')
			if end >= 0 {
				out.WriteString(value[:end+1])
				value = value[end+1:]
				continue
			}
		}
		r, size := utf8.DecodeRuneInString(value)
		if r == utf8.RuneError && size == 0 {
			break
		}
		out.WriteRune(r)
		visible++
		value = value[size:]
	}
	out.WriteString("…")
	if strings.Contains(out.String(), "\x1b[") {
		out.WriteString(ansiReset)
	}
	return out.String()
}

func visibleLen(value string) int {
	visible := 0
	for len(value) > 0 {
		if strings.HasPrefix(value, "\x1b[") {
			end := strings.IndexByte(value, 'm')
			if end >= 0 {
				value = value[end+1:]
				continue
			}
		}
		_, size := utf8.DecodeRuneInString(value)
		if size == 0 {
			break
		}
		visible++
		value = value[size:]
	}
	return visible
}

func styled(value, style string) string {
	if style == "" || value == "" {
		return value
	}
	return style + value + ansiReset
}

func footerForScreen(screen Screen) string {
	switch screen {
	case ScreenConfirmation:
		return "enter confirm/run • q cancel without changing files • ctrl+c quit"
	case ScreenRunning:
		return "working sequentially • ctrl+c quit • final report shows recovery guidance"
	case ScreenReport:
		return "enter main menu • f failures only • ↑↓/PgUp/PgDn scroll • q back/quit • ctrl+c quit"
	case ScreenHelp:
		return "q return • esc return • ctrl+c quit"
	case ScreenModuleList:
		return "j/k move • space toggle • a all • n none • enter continue • q back"
	case ScreenFlowInfo:
		return "j/k move • enter select • q back • ctrl+c quit"
	case ScreenStartupError:
		return "open Terminal and rerun the command shown above"
	default:
		return "j/k move • enter select • ? help • q quit • ctrl+c quit"
	}
}

func statusForModel(m Model) string {
	status := ""
	if m.terminal.Compact {
		status = styled("Compact layout", ansiWarning) + " · critical actions and labels remain visible"
	} else {
		switch m.screen {
		case ScreenRunning:
			completed := m.progress.CompletedSteps
			total := m.progress.TotalSteps
			if total == 0 {
				total = len(m.plan.Steps)
			}
			status = fmt.Sprintf("%s · Overall progress: %d/%d", styled("Working", ansiBlue), completed, total)
		case ScreenReport:
			switch {
			case m.report.Totals.Failed > 0 || m.report.Totals.Cancelled > 0:
				status = statusCell(installer.StatusFailed) + " · Review recovery guidance"
			case m.report.Totals.NeedsReview > 0:
				status = statusCell(installer.StatusUnmanaged) + " · Backup confirmation needed"
			default:
				status = statusCell(installer.StatusUnchanged) + " · Final report ready"
			}
		case ScreenStartupError:
			status = statusCell(installer.StatusFailed) + " · Interactive startup blocked"
		default:
			status = styled("Preview only", ansiBlue) + " · No files change before confirmation"
		}
	}
	if badge := scrollBadge(m); badge != "" {
		return badge + " · " + status
	}
	return status
}

func scrollBadge(m Model) string {
	if m.terminal.Width <= 0 || m.terminal.Height <= 0 {
		return ""
	}
	_, height := contentViewport(m.terminal)
	lines := m.contentLines()
	if len(lines) <= height {
		return ""
	}
	start := clampScroll(m.scroll, len(lines), height) + 1
	return styled(fmt.Sprintf("↑↓ %d-%d/%d", start, min(start+height-1, len(lines)), len(lines)), ansiBlue)
}

func configTargetStateLabel(state installer.ConfigTargetState) string {
	switch state {
	case installer.ConfigTargetMissing:
		return "Missing; the installer can create it"
	case installer.ConfigTargetManaged:
		return "Already managed by this repo"
	case installer.ConfigTargetUnmanaged:
		return "Existing local file; backup needed"
	case installer.ConfigTargetBrokenSymlink:
		return "Broken link; backup needed"
	default:
		return "Needs manual review"
	}
}

func automationLevelLabel(level installer.AutomationLevel) string {
	switch level {
	case installer.AutomationAutomatic:
		return "Automatic when safe"
	case installer.AutomationConfirmationRequired:
		return "Needs your confirmation"
	case installer.AutomationReportOnly:
		return "Preview/report only"
	case installer.AutomationManualOnly:
		return "Manual action"
	default:
		return "Needs review"
	}
}
