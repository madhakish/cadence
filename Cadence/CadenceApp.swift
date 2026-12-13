import SwiftUI
import SwiftData

@main
struct CadenceApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var bootstrap = AppBootstrap()

    init() {
        // Lock Screen commands run in this process; give them the store.
        WorkoutCommandHandler.install()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if RenderLab.isRequested {
                    RenderLabView()
                } else if let container = bootstrap.container {
                    ThemedRoot()
                        .modelContainer(container)
                        .task(id: ObjectIdentifier(container)) {
                            // The watch shares the real store only, never a temporary session.
                            guard !bootstrap.isTemporary else { return }
                            PhoneWatchLink.shared.activate(container: container)
                        }
                        .task { StudioRenderer.shared.prewarm() }
                        .onChange(of: scenePhase) { _, phase in
                            if phase == .active, !bootstrap.isTemporary { PhoneWatchLink.shared.pushPlan() }
                            guard phase == .background, !bootstrap.isTemporary else { return }
                            do { try BackupCheckpointService.create(context: container.mainContext, reason: "background") }
                            catch { BackupCheckpointService.recordFailure(error) }
                        }
                } else {
                    StartupRecoveryView(bootstrap: bootstrap)
                }
            }
            // Over the app, never in front of its startup: see LaunchSplashView.
            .launchSplash()
        }
    }
}

@MainActor
final class AppBootstrap: ObservableObject {
    @Published private(set) var container: ModelContainer?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isTemporary = false

    /// The bootstrap the running app owns, so a Lock Screen command reaching
    /// this process works on the same container the views observe.
    private(set) static var current: AppBootstrap?

    init() {
        defer { AppBootstrap.current = self }
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--visual-proof") {
            loadVisualProofStore()
            return
        }
#endif
        loadPersistentStore()
    }

    /// The bootstrap a command should use: the app's own when a scene has
    /// created it, otherwise one opened the same way (a background relaunch
    /// to service a Lock Screen tap, before any window exists).
    static func forCommands() -> AppBootstrap {
        current ?? AppBootstrap()
    }

#if DEBUG
    /// A disposable, deterministic store used only by the screenshot suite.
    /// It gives visual review a realistic open session without ever reading or
    /// mutating the developer's simulator data.
    private func loadVisualProofStore() {
        do {
            let loaded = try makeContainer(
                migrationPlan: CadencePre72MigrationPlan.self,
                isStoredInMemoryOnly: true
            )
            try prepare(loaded)
            try VisualProofSeed.install(in: loaded.mainContext)
            isTemporary = true
            container = loaded
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't prepare the visual-proof fixture: \(error.localizedDescription)"
        }
    }
#endif

    func loadPersistentStore() {
        container = nil
        errorMessage = nil
        isTemporary = false
        let candidates: [(String, () throws -> ModelContainer)] = [
            // Newest shipped checksum first; older installs retain their
            // complete, non-destructive staged upgrade paths.
            ("V15 staged migration", { try self.makeContainer(migrationPlan: CadenceV15MigrationPlan.self) }),
            ("V14 staged migration", { try self.makeContainer(migrationPlan: CadenceV14MigrationPlan.self) }),
            ("V13 staged migration", { try self.makeContainer(migrationPlan: CadenceV13MigrationPlan.self) }),
            ("V12 staged migration", { try self.makeContainer(migrationPlan: CadenceV12MigrationPlan.self) }),
            ("V11 staged migration", { try self.makeContainer(migrationPlan: CadenceV11MigrationPlan.self) }),
            ("V10 staged migration", { try self.makeContainer(migrationPlan: CadenceV10MigrationPlan.self) }),
            ("V9 staged migration", { try self.makeContainer(migrationPlan: CadenceV9MigrationPlan.self) }),
            ("V8 staged migration", { try self.makeContainer(migrationPlan: CadenceV8MigrationPlan.self) }),
            ("V7 staged migration", { try self.makeContainer(migrationPlan: CadenceV7MigrationPlan.self) }),
            ("V6 staged migration", { try self.makeContainer(migrationPlan: CadenceV6MigrationPlan.self) }),
            ("V5 staged migration", { try self.makeContainer(migrationPlan: CadenceV5MigrationPlan.self) }),
            ("V4 staged migration", { try self.makeContainer(migrationPlan: CadenceV4MigrationPlan.self) }),
            ("V3 staged migration", { try self.makeContainer(migrationPlan: CadenceV3MigrationPlan.self) }),
            ("pre-72 staged migration", { try self.makeContainer(migrationPlan: CadencePre72MigrationPlan.self) }),
            ("72 staged migration", { try self.makeContainer(migrationPlan: Cadence72MigrationPlan.self) }),
            // Builds before the schema repair changed the advertised V1
            // checksum in place. If an installed checksum is not one of the
            // two snapshots we know by name, let Core Data infer the same
            // additive lightweight migration from the store metadata. This is
            // non-destructive and is deliberately the last attempt.
            ("inferred lightweight migration", { try self.makeUnplannedContainer() }),
        ]
        var failures: [String] = []
        for (label, open) in candidates {
            let loaded: ModelContainer
            do {
                loaded = try open()
            } catch {
                let nsError = error as NSError
                failures.append("\(label): \(nsError.domain) \(nsError.code)")
                continue
            }
            do {
                try prepare(loaded)
                container = loaded
                return
            } catch {
                let nsError = error as NSError
                errorMessage = "Cadence opened your store with \(label), but could not finish its "
                    + "non-destructive data preparation (\(nsError.domain) \(nsError.code)): "
                    + error.localizedDescription
                return
            }
        }
        errorMessage = "Cadence could not match this store to a supported schema. "
            + failures.joined(separator: " · ")
    }

    func openTemporaryStore() {
        do {
            let loaded = try makeContainer(
                migrationPlan: CadencePre72MigrationPlan.self,
                isStoredInMemoryOnly: true
            )
            try prepare(loaded)
            isTemporary = true
            container = loaded
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func makeContainer<Plan: SchemaMigrationPlan>(
        migrationPlan: Plan.Type,
        isStoredInMemoryOnly: Bool = false
    ) throws -> ModelContainer {
        let schema = Schema(versionedSchema: CadenceSchemaV16.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: isStoredInMemoryOnly)
        return try ModelContainer(
            for: schema,
            migrationPlan: migrationPlan,
            configurations: config
        )
    }

    private func makeUnplannedContainer() throws -> ModelContainer {
        let schema = Schema(versionedSchema: CadenceSchemaV16.self)
        let config = ModelConfiguration(schema: schema)
        return try ModelContainer(for: schema, migrationPlan: nil, configurations: config)
    }

    private func prepare(_ container: ModelContainer) throws {
        try Seeder.seedIfNeeded(context: container.mainContext)
        try Seeder.syncLibrary(context: container.mainContext)
    }
}

private struct StartupRecoveryView: View {
    @ObservedObject var bootstrap: AppBootstrap

    var body: some View {
        ContentUnavailableView {
            Label("Cadence couldn't open your training data", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text("Your store was not deleted. Retry first; a temporary session is available if you need the app at the gym, but it will not persist.")
        } actions: {
            Button("Retry", action: bootstrap.loadPersistentStore)
                .buttonStyle(.borderedProminent)
            Button("Open temporary session", action: bootstrap.openTemporaryStore)
                .buttonStyle(.bordered)
            if let message = bootstrap.errorMessage {
                Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .padding()
    }
}

/// Reads the persisted theme, mirrors it into `Theme.name`, and applies the
/// tint + colour scheme app-wide. The tab selection and both live timers are
/// hoisted ABOVE the `.id(theme)` refresh so switching themes (from Settings)
/// rebuilds the tree with the new palette without bouncing you back to the
/// first tab or swapping a running rest for a fresh, idle `RestTimer`.
struct ThemedRoot: View {
    @Query private var settings: [AppSettings]
    @State private var tab = 0
    @State private var restTimer = RestTimer()
    @State private var workoutClock = WorkoutClock()
    @StateObject private var persistenceErrors = PersistenceErrorCenter.shared

    private var theme: ThemeName {
        ThemeName(rawValue: settings.first?.themeNameRaw ?? "carbon") ?? .carbon
    }

    var body: some View {
        Theme.name = theme // keep the static mirror current for every read this render
        return RootView(selection: $tab)
            .environment(restTimer)
            .environment(workoutClock)
            .tint(Theme.accent)
            .preferredColorScheme(theme.colorScheme)
            .id(theme)
            .alert("Couldn't save", isPresented: Binding(
                get: { persistenceErrors.message != nil },
                set: { if !$0 { persistenceErrors.message = nil } }
            )) {
                Button("OK") { persistenceErrors.message = nil }
            } message: {
                Text(persistenceErrors.message ?? "")
            }
    }
}
