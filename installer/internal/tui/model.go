package tui

import (
	"slices"

	tea "github.com/charmbracelet/bubbletea"

	"github.com/aogallo/dotfiles/installer/internal/installer"
	"github.com/aogallo/dotfiles/installer/internal/runner"
)

// Screen identifies the active installer view.
type Screen string

const (
	ScreenMainMenu     Screen = "main_menu"
	ScreenStartupError Screen = "startup_error"
	ScreenFlowInfo     Screen = "flow_info"
	ScreenModuleList   Screen = "module_list"
	ScreenActionPlan   Screen = "action_plan"
	ScreenConfirmation Screen = "confirmation"
	ScreenRunning      Screen = "running"
	ScreenReport       Screen = "report"
	ScreenHelp         Screen = "help"
	ScreenExit         Screen = "exit"
)

// MenuItem is a top-level action shown in the main menu.
type MenuItem struct {
	Label string
	Flow  installer.Flow
}

// Model is the root Bubble Tea model for the installer TUI.
type Model struct {
	screen          Screen
	helpReturn      Screen
	startupError    StartupError
	terminal        TerminalSession
	progress        ProgressSession
	menuItems       []MenuItem
	cursor          int
	dryRun          bool
	selectedFlow    installer.Flow
	modules         []installer.Module
	selectedModules map[installer.ModuleID]bool
	selectionError  string
	sourceRoot      string
	plan            installer.Plan
	report          installer.Report
	scroll          int
	failuresOnly    bool
	exitCode        installer.ExitCode
	runner          runner.Runner
	results         map[string]runner.Result
}

type StartupError struct {
	Reason  string
	Command string
	Details string
}

type TerminalSession struct {
	Interactive bool
	Width       int
	Height      int
	Compact     bool
}

type ProgressSession struct {
	CurrentStepIndex  int
	TotalSteps        int
	ActiveStepID      string
	ActiveModuleID    installer.ModuleID
	ActiveDescription string
	CompletedSteps    int
	RecentResults     []ProgressResult
	Cancelled         bool
	IncompleteStepIDs []string
}

type ProgressResult struct {
	StepID  string
	Status  installer.ActionStatus
	Message string
	Details string
}

// NewModel creates the initial installer TUI model.
func NewModel() Model {
	modules := installer.Modules()
	selectedModules := make(map[installer.ModuleID]bool, len(modules))
	for _, module := range modules {
		selectedModules[module.ID] = true
	}

	return Model{
		screen:   ScreenMainMenu,
		terminal: TerminalSession{Interactive: true},
		menuItems: []MenuItem{
			{Label: "start installation", Flow: installer.FlowInstall},
			{Label: "sync configs", Flow: installer.FlowSync},
			{Label: "Upgrade tools", Flow: installer.FlowUpgrade},
			{Label: "quit", Flow: installer.FlowQuit},
		},
		dryRun:          true,
		modules:         modules,
		selectedModules: selectedModules,
		report:          installer.NewReport(installer.FlowInstall),
		exitCode:        installer.ExitSuccess,
		runner:          runner.ExecRunner{},
		results:         map[string]runner.Result{},
	}
}

// NewModelWithRoot creates the installer model with an explicit runtime source directory.
func NewModelWithRoot(root string) Model {
	model := NewModel()
	model.sourceRoot = root
	return model
}

// sourceRootPath returns the prepared runtime directory or the local repository root in development.
func (m Model) sourceRootPath() string {
	if m.sourceRoot != "" {
		return m.sourceRoot
	}
	return repositoryRoot()
}

func (m *Model) resetModuleSelection() {
	m.modules = installer.Modules()
	m.selectedModules = make(map[installer.ModuleID]bool, len(m.modules))
	for _, module := range m.modules {
		m.selectedModules[module.ID] = true
	}
	m.selectionError = ""
}

func (m *Model) setAllModulesSelected(selected bool) {
	for _, module := range m.modules {
		m.selectedModules[module.ID] = selected
	}
	m.selectionError = ""
}

func (m *Model) toggleCurrentModule() {
	if m.cursor < 0 || m.cursor >= len(m.modules) {
		return
	}
	moduleID := m.modules[m.cursor].ID
	m.selectedModules[moduleID] = !m.selectedModules[moduleID]
	m.selectionError = ""
}

func (m Model) selectedModuleCount() int {
	count := 0
	for _, module := range m.modules {
		if m.selectedModules[module.ID] {
			count++
		}
	}
	return count
}

func (m Model) selectedModuleIDs() []installer.ModuleID {
	ids := make([]installer.ModuleID, 0, m.selectedModuleCount())
	for _, module := range m.modules {
		if m.selectedModules[module.ID] {
			ids = append(ids, module.ID)
		}
	}
	return ids
}

func modulesForFlow(modules []installer.Module, flow installer.Flow) []installer.Module {
	filtered := make([]installer.Module, 0, len(modules))
	for _, module := range modules {
		for _, supportedFlow := range module.SupportedFlows {
			if supportedFlow == flow {
				filtered = append(filtered, module)
				break
			}
		}
	}
	return filtered
}

func (m *Model) initializeModuleSelection(flow installer.Flow) {
	m.modules = modulesForFlow(installer.Modules(), flow)
	m.selectedModules = make(map[installer.ModuleID]bool, len(m.modules))
	for _, module := range m.modules {
		m.selectedModules[module.ID] = true
	}
	m.selectionError = ""
	m.cursor = 0
}

func NewStartupErrorModel(err StartupError) Model {
	model := NewModel()
	model.screen = ScreenStartupError
	model.startupError = err
	model.exitCode = installer.ExitFailure
	model.terminal.Interactive = false
	return model
}

// Init performs startup work for the TUI.
func (m Model) Init() tea.Cmd {
	return nil
}

// MenuItems returns a copy of the top-level menu items.
func (m Model) MenuItems() []MenuItem {
	return slices.Clone(m.menuItems)
}

// Cursor returns the selected main-menu index.
func (m Model) Cursor() int {
	return m.cursor
}

// DryRun reports whether the session starts in dry-run mode.
func (m Model) DryRun() bool {
	return m.dryRun
}

// Screen returns the active installer view.
func (m Model) Screen() Screen {
	return m.screen
}

// SelectedFlow returns the currently selected top-level flow.
func (m Model) SelectedFlow() installer.Flow {
	return m.selectedFlow
}

// ExitCode returns the process exit code represented by the model.
func (m Model) ExitCode() int {
	return int(m.exitCode)
}

// Modules returns a copy of the installer module list.
func (m Model) Modules() []installer.Module {
	return slices.Clone(m.modules)
}

// Plan returns the current action plan.
func (m Model) Plan() installer.Plan {
	return m.plan
}

// Report returns the current installation report.
func (m Model) Report() installer.Report {
	return m.report
}

// StartupError returns the current startup guidance, if any.
func (m Model) StartupError() StartupError {
	return m.startupError
}

// Terminal returns the current terminal rendering state.
func (m Model) Terminal() TerminalSession {
	return m.terminal
}
