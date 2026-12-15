import SwiftUI

@main
struct VantagePMApp: App {
    @State private var store = AppStore()
    @State private var cloud = CloudSync()
    @AppStorage("theme") private var theme = "system"
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(cloud)
                .task {
                    cloud.attach(store)
                    await cloud.refresh()
                }
                .preferredColorScheme(theme == "dark" ? .dark : theme == "light" ? .light : nil)
                .onChange(of: scenePhase) { _, phase in
                    if phase != .active { store.saveNow() }
                    if phase == .active { Task { await cloud.refresh() } }
                }
        }
    }
}

enum AppSection: String, CaseIterable, Identifiable {
    case dashboard, tasks, projects, calendar, team, reports, audit, settings, more
    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"; case .tasks: "Tasks"; case .projects: "Projects"
        case .calendar: "Calendar"; case .team: "Team"; case .reports: "Reports"
        case .audit: "WCAG Audit"; case .settings: "Settings"; case .more: "More"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: "square.grid.2x2"; case .tasks: "checklist"; case .projects: "folder"
        case .calendar: "calendar"; case .team: "person.3"; case .reports: "chart.bar"
        case .audit: "checkmark.shield"; case .settings: "gearshape"; case .more: "ellipsis"
        }
    }
}

/// Main navigation. `.sidebarAdaptable` shows a tab bar on iPhone (and on a folded
/// iPhone Duo) and a sidebar on iPad and on an unfolded iPhone Duo. The selected
/// section is kept in SceneStorage, so folding or unfolding never loses your place.
struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @SceneStorage("section") private var section: AppSection = .dashboard
    @AppStorage("appMode") private var appMode = "a11y"
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false

    private var compact: Bool { sizeClass == .compact }
    private var secondary: [AppSection] {
        appMode == "pm" ? [.team, .reports, .settings] : [.team, .reports, .audit, .settings]
    }

    var body: some View {
        TabView(selection: $section) {
            Tab(AppSection.dashboard.title, systemImage: AppSection.dashboard.symbol, value: AppSection.dashboard) {
                DashboardView(section: $section)
            }
            Tab(AppSection.tasks.title, systemImage: AppSection.tasks.symbol, value: AppSection.tasks) {
                TasksView()
            }
            Tab(AppSection.calendar.title, systemImage: AppSection.calendar.symbol, value: AppSection.calendar) {
                CalendarView()
            }
            Tab(AppSection.projects.title, systemImage: AppSection.projects.symbol, value: AppSection.projects) {
                ProjectsView()
            }
            if compact {
                // iPhone and folded iPhone Duo: one More tab with a single navigation stack,
                // so there is only ever one Back button.
                Tab(AppSection.more.title, systemImage: AppSection.more.symbol, value: AppSection.more) {
                    NavigationStack {
                        List(secondary) { s in
                            NavigationLink {
                                screen(for: s)
                            } label: {
                                Label(s.title, systemImage: s.symbol)
                            }
                        }
                        .navigationTitle("More")
                    }
                }
            } else {
                // iPad and unfolded iPhone Duo: each screen gets its own sidebar item.
                TabSection("More") {
                    ForEach(secondary) { s in
                        Tab(s.title, systemImage: s.symbol, value: s) {
                            NavigationStack { screen(for: s) }
                        }
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .onChange(of: appMode) { _, mode in
            if mode == "pm" && section == .audit { section = .dashboard }
        }
        .onChange(of: compact, initial: true) { _, isCompact in
            // Keep you in the same area when the Duo folds or unfolds.
            if isCompact && secondary.contains(section) { section = .more }
            if !isCompact && section == .more { section = .settings }
        }
        .sheet(isPresented: Binding(get: { !hasSeenOnboarding }, set: { if !$0 { hasSeenOnboarding = true } })) {
            OnboardingView()
                .interactiveDismissDisabled()
        }
    }

    @ViewBuilder
    private func screen(for s: AppSection) -> some View {
        switch s {
        case .team: TeamView()
        case .reports: ReportsView()
        case .audit: AuditView()
        default: SettingsView()
        }
    }
}

struct OnboardingView: View {
    @AppStorage("appMode") private var appMode = "a11y"
    @AppStorage("userName") private var userName = ""
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("VantagePM helps you plan projects, track tasks and time, and run WCAG audits. It works fully with VoiceOver, Dynamic Type, and Voice Control.")
                }
                Section("Your name") {
                    TextField("Name", text: $userName)
                        .textContentType(.name)
                }
                Section {
                    Picker("Mode", selection: $appMode) {
                        Text("Digital Accessibility").tag("a11y")
                        Text("Project Management").tag("pm")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("How will you use VantagePM?")
                } footer: {
                    Text("Project Management mode hides the WCAG audit. You can change this later in Settings.")
                }
            }
            .navigationTitle("Welcome to VantagePM")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Get Started") { hasSeenOnboarding = true }
                }
            }
        }
    }
}
