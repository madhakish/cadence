import SwiftUI
import SwiftData
import CadenceCore

/// The one exercise-finding surface (issue #63). Search first, then two
/// composable filters, then Favorites and Recent, then the categories as
/// collapsed groups that state their counts — nobody scrolls the whole
/// catalog to find one lift. A filter reveals only the groups with matches,
/// opened; clearing it returns every group, collapsed, except the ones the
/// user opened themselves. Shelved lifts stay visible — with their badge — so
/// coming back to them is a decision, not an accident, unless the caller asks
/// for programmable exercises only.
///
/// Without `onSelect` a row navigates to the exercise's detail (the library).
/// With it a row selects, and the ⓘ opens the detail OVER the browser, so the
/// search text and active filters survive the inspection — picking after
/// reading never restarts the hunt. Every picker is this view plus a
/// selection closure; nothing else. Web twin: `exerciseBrowser` in
/// views/settings.js.
struct ExerciseBrowser: View {
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }, sort: \WorkoutSession.date, order: .reverse)
    private var completedSessions: [WorkoutSession]
    @State private var search = ""
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var searchFocused: Bool
    @State private var movementFilter: MovementPattern?
    @State private var typeFilter: ExerciseType?
    @State private var openedCategories: Set<ExerciseCategory> = []
    @State private var detailExercise: Exercise?
    @State private var showNewExercise = false
    var equipmentPolicy: EquipmentPolicy = .any
    var availableOnly = false
    var onSelect: ((Exercise) -> Void)? = nil

    // A plain List pins section headers over the first lift at large sizes.
    // Keep the VoiceOver heading and let it scroll with its group.
    private func groupHeading(_ title: String) -> some View {
        Text(title)
            .font(.display(.headline))
            .foregroundStyle(.secondary)
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
            .listRowBackground(Theme.background)
            .listRowSeparator(.hidden)
    }

    private var isFiltering: Bool {
        !search.isEmpty || movementFilter != nil || typeFilter != nil
    }

    private var visibleExercises: [Exercise] {
        let term = search.isEmpty ? nil : ExerciseSearch.preparedTerm(search)
        return exercises.filter { exercise in
            if !equipmentPolicy.allows(exerciseType: exercise.typeRaw) { return false }
            if availableOnly, !exercise.isAvailableForProgramming { return false }
            if let term, !exercise.matchesSearch(preparedTerm: term) { return false }
            if !ExerciseSearch.matchesMovement(movementFilter, primary: exercise.movementPattern,
                                               secondary: exercise.secondaryMovementPattern) { return false }
            if let typeFilter, exercise.type != typeFilter { return false }
            return true
        }
    }

    /// Recent lifts resolved against the visible list, so the same search,
    /// filters, policy, and availability apply to them. The session walk is
    /// lazy: only as many sessions as the cap needs are touched per pass.
    private func recentExercises(in visible: [Exercise]) -> [Exercise] {
        let names = ExerciseSearch.recentNames(sessionsNewestFirst: completedSessions.lazy.map { session in
            session.orderedExercises.compactMap { $0.exercise?.name }
        })
        return names.compactMap { name in visible.first { $0.name == name } }
    }

    /// While filtering, a group is open exactly when it has matches; the
    /// user's own toggles are remembered only for the unfiltered list.
    private func isExpanded(_ category: ExerciseCategory, hasMatches: Bool) -> Binding<Bool> {
        Binding(
            get: { isFiltering ? hasMatches : openedCategories.contains(category) },
            set: { open in
                guard !isFiltering else { return }
                if open { openedCategories.insert(category) } else { openedCategories.remove(category) }
            }
        )
    }

    private func clearFilters() {
        searchFocused = false
        search = ""
        movementFilter = nil
        typeFilter = nil
    }

    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search exercises", text: $search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit { searchFocused = false }
                .accessibilityLabel("Search exercises")
                .accessibilityIdentifier("exercise-search")
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(Theme.background)
    }

    var body: some View {
        let visible = visibleExercises
        List {
            Section {
                Menu {
                    Picker("Movement", selection: $movementFilter) {
                        Text("All movements").tag(MovementPattern?.none)
                        ForEach(MovementPattern.allCases, id: \.self) { pattern in
                            Text(pattern.name).tag(MovementPattern?.some(pattern))
                        }
                    }
                } label: {
                    filterLabel("Movement", value: movementFilter?.name ?? "All movements")
                }
                .accessibilityLabel("Movement")
                .accessibilityValue(movementFilter?.name ?? "All movements")
                .accessibilityIdentifier("exercise-movement-filter")
                Menu {
                    Picker("Equipment", selection: $typeFilter) {
                        Text("All equipment").tag(ExerciseType?.none)
                        ForEach(ExerciseType.allCases, id: \.self) { type in
                            Text(type.rawValue).tag(ExerciseType?.some(type))
                        }
                    }
                } label: {
                    filterLabel("Equipment", value: typeFilter?.rawValue ?? "All equipment")
                }
                .accessibilityLabel("Equipment")
                .accessibilityValue(typeFilter?.rawValue ?? "All equipment")
                .accessibilityIdentifier("exercise-equipment-filter")
                if equipmentPolicy == .freeWeightsOnly {
                    Label("This program hides timed cardio. Choose Any equipment in Edit program to include it.",
                          systemImage: "line.3.horizontal.decrease.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if isFiltering, !visible.isEmpty {
                    Button("Clear filters") { clearFilters() }
                }
            }
            if visible.isEmpty {
                // The empty state says how to widen the hunt, with both ways
                // out beside it — the same copy on web.
                Section {
                    Text(Copy.noExercisesMatch).foregroundStyle(.secondary)
                    if isFiltering {
                        Button("Clear filters") { clearFilters() }
                    }
                    Button("New exercise") { showNewExercise = true }
                }
            } else {
                let favorites = visible.filter(\.isFavorite)
                Section {
                    groupHeading("Favorites")
                    if favorites.isEmpty {
                        Text(exercises.contains(where: \.isFavorite) ? "No favorites match these filters." : "Star a lift to keep it here.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(favorites) { exercise in row(exercise) }
                    }
                }
                .accessibilityIdentifier("exercise-favorites")
                let recent = recentExercises(in: visible)
                if !recent.isEmpty {
                    Section {
                        groupHeading("Recent")
                        ForEach(recent) { exercise in row(exercise) }
                    }
                }
                ForEach(ExerciseCategory.allCases, id: \.self) { category in
                    let inCategory = visible.filter { $0.category == category }
                    if !isFiltering || !inCategory.isEmpty {
                        Section {
                            DisclosureGroup(isExpanded: isExpanded(category, hasMatches: !inCategory.isEmpty)) {
                                ForEach(inCategory) { exercise in row(exercise) }
                            } label: {
                                HStack {
                                    if !dynamicTypeSize.isAccessibilitySize {
                                        EquipmentContextImage(category: category)
                                    }
                                    Text(category.rawValue).font(.headline)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    Text("\(inCategory.count)")
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { searchBar }
        .listStyle(.plain)
        .themeListBackground()
        .listSectionSpacing(.compact)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Search") { searchFocused = false }
                    .accessibilityIdentifier("exercise-search-done")
            }
        }
        .sheet(item: $detailExercise) { exercise in
            NavigationStack {
                ExerciseDetailView(exercise: exercise)
            }
        }
        .sheet(isPresented: $showNewExercise) { NewExerciseView() }
    }

    private func filterLabel(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundStyle(.primary)
            HStack(alignment: .top, spacing: 8) {
                Text(value)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down").accessibilityHidden(true)
            }
            .foregroundStyle(Theme.accent)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ exercise: Exercise) -> some View {
        if let onSelect {
            HStack {
                Button {
                    onSelect(exercise)
                } label: {
                    LibraryRow(exercise: exercise).foregroundStyle(.primary)
                }
                ExerciseFavoriteButton(exercise: exercise)
                // Detail preview OVER the browser (issue #66): the sheet keeps
                // the search text and active filters, so inspecting never
                // restarts the hunt.
                Button {
                    detailExercise = exercise
                } label: {
                    Image(systemName: "info.circle")
                        .foregroundStyle(Theme.accent)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("\(exercise.name) — muscles, history, and settings")
            }
            .buttonStyle(.borderless)
        } else {
            HStack {
                NavigationLink {
                    ExerciseDetailView(exercise: exercise)
                } label: {
                    LibraryRow(exercise: exercise)
                }
                ExerciseFavoriteButton(exercise: exercise)
            }
        }
    }
}

/// Shared by the browser and detail: starring never selects or prescribes a
/// lift, and a failed write uses the app's visible rollback/error path.
struct ExerciseFavoriteButton: View {
    @Environment(\.modelContext) private var context
    @Bindable var exercise: Exercise

    var body: some View {
        Button {
            PersistenceErrorCenter.shared.toggleFavorite(exercise, context: context)
        } label: {
            Image(systemName: exercise.isFavorite ? "star.fill" : "star")
                .foregroundStyle(exercise.isFavorite ? Theme.accent : .secondary)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("\(exercise.isFavorite ? "Remove" : "Add") \(exercise.name) \(exercise.isFavorite ? "from" : "to") Favorites")
        .accessibilityValue(exercise.isFavorite ? "Favorite" : "Not a favorite")
    }
}

struct LibraryRow: View {
    let exercise: Exercise
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(exercise.name).font(.display(.headline))
                Text("\(exercise.movementPattern.name) · \(exercise.typeRaw) · \(exercise.loadBasis.label)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if exercise.isShelved {
                Text(Copy.shelved)
                    .font(.caption.bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Theme.hardStop.opacity(0.25), in: RoundedRectangle(cornerRadius: 2))
                    .foregroundStyle(Theme.hardStop)
            }
            if exercise.isUnilateral {
                Text("per side").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
