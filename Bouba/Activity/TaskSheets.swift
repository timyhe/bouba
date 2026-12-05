import SwiftUI

// MARK: - Task detail

extension View {
    /// Presents `TaskDetailSheet` for `task` on `day`, opened at exactly the height of its content.
    func taskDetailSheet(_ task: Binding<CareTask?>, day: LocalDate) -> some View {
        modifier(TaskDetailPresenter(task: task, day: day))
    }
}

/// A sheet only honors the detents it has when it first presents; changing them afterwards
/// (as the content measures itself) is ignored and it stays at medium. So this lays out an
/// invisible copy of the content first, then presents the sheet already sized to it.
private struct TaskDetailPresenter: ViewModifier {
    @Environment(AppStore.self) private var store
    @Binding var task: CareTask?
    let day: LocalDate
    @State private var measuring = false
    @State private var shown: Shown?
    @State private var contentHeight: CGFloat?

    /// The task and the day it was opened for, so a change of day underneath doesn't change the sheet.
    struct Shown: Identifiable {
        let taskID: TaskID
        let day: LocalDate
        var id: TaskID { taskID }
    }

    func body(content: Content) -> some View {
        content
            .background(alignment: .top) {
                if measuring, let task, let live = store.task(task.id) {
                    TaskDetailBody(task: live, day: day)
                        .padding(.horizontal, TaskDetailSheet.sideInset)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .allowsHitTesting(false)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                            guard measuring else { return }
                            measuring = false
                            contentHeight = height
                            shown = Shown(taskID: task.id, day: day)
                        }
                }
            }
            .onChange(of: task?.id) { _, id in measuring = id != nil && shown == nil }
            .sheet(item: $shown, onDismiss: { task = nil }) { shown in
                TaskDetailSheet(taskID: shown.taskID, day: shown.day, contentHeight: contentHeight).solidSheet()
            }
    }
}

struct TaskDetailSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let taskID: TaskID
    /// The day it was opened for, so a change of day underneath doesn't change what it shows.
    let day: LocalDate
    /// The content's height, measured before presenting, so short tasks open hugging it.
    var contentHeight: CGFloat? = nil

    @State private var editing = false
    @State private var writingNote = false

    /// The floating sheet's inset from each screen edge, so the measuring copy wraps text the same.
    static let sideInset: CGFloat = 9
    /// Added to the content's height for a sheet that hugs it: the inline nav bar and drag
    /// indicator above (~66pt), less the ~22pt the floating sheet adds below a `.height` detent,
    /// leaving the content's own 20pt padding as the bottom margin. Measured on iOS 27.
    private static let chromeHeight: CGFloat = 44

    var body: some View {
        NavigationStack {
            Group {
                if let task = store.task(taskID) {
                    ScrollView {
                        TaskDetailBody(task: task, day: day,
                                       onWriteNote: { writingNote = true })
                    }
                    // The content's own 20pt bottom padding is the margin, so skip the bottom safe area.
                    .ignoresSafeArea(.container, edges: .bottom)
                    // Content that fits doesn't bounce, so a drag on it moves the sheet, not the page.
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    ContentUnavailableView("Task removed", image: "trash")
                }
            }
            .navigationTitle(store.task(taskID)?.title ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", icon: "cross") { dismiss() }
                }
                if let task = store.task(taskID), store.isOwner(of: task.petID) {
                    ToolbarItem(placement: .primaryAction) {
                        Button { editing = true } label: { Text("Edit").font(.bouba(.body, .medium)) }
                    }
                }
            }
            .sheet(isPresented: $editing) {
                if let task = store.task(taskID) {
                    TaskEditorSheet(task: task, petID: task.petID, onDelete: { dismiss() })
                        .solidSheet()
                }
            }
            .sheet(isPresented: $writingNote) {
                CompletionNoteSheet(taskID: taskID, day: day).solidSheet()
            }
        }
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
    }

    /// Without history there's nothing more to show, so the sheet stays at its content's own height, however tall
    /// (long notes included), instead of dragging up to empty space. Only content too tall for the screen opens full.
    /// With history it opens small and drags up to full for the history below. Read once as it presents; the sheet
    /// ignores later changes to its detents.
    private var detents: Set<PresentationDetent> {
        let hasHistory = store.completions(of: taskID).contains { $0.day != day }
        guard let fitted = fittedHeight, !hasHistory else { return [smallDetent, .large] }
        return fitted < Self.screenHeight * Self.maxFittedFraction ? [.height(fitted)] : [.large]
    }

    /// The tallest a hugging sheet gets, as a share of the screen, before it opens full height instead: about where
    /// the full-height sheet's top sits, below the status bar.
    private static let maxFittedFraction: CGFloat = 0.9

    private var fittedHeight: CGFloat? { contentHeight.map { ($0 + Self.chromeHeight).rounded() } }

    private static var screenHeight: CGFloat {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.height }.first ?? 874
    }

    /// Opens small: hugging short content, or at half height when there's more, then drags up to full.
    private var smallDetent: PresentationDetent {
        guard let fitted = fittedHeight else { return .medium }
        return fitted < Self.screenHeight / 2 ? .height(fitted) : .medium
    }
}

/// The detail sheet's content, also laid out invisibly beforehand to size the sheet.
private struct TaskDetailBody: View {
    @Environment(AppStore.self) private var store
    let task: CareTask
    let day: LocalDate
    var onWriteNote: () -> Void = {}
    @State private var confirmUndo = false
    @State private var lightbox: LightboxItem?
    /// "I'll do it" and the "on it" banner share one frame, so claiming grows the button into the banner.
    /// Mark complete and the green "Done" banner do the same.
    @Namespace private var claimMorph
    /// Bumped when the task is completed while the sheet is open, so the banner's check bounces once.
    @State private var completedPop = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The button and banner cross-fade inside the shared frame; Reduce Motion keeps only the fade.
    private var claimTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97))
    }

    var body: some View {
        let pet = store.pets.first { $0.id == task.petID } ?? store.pet
        let occurrence = store.occurrence(task.id, on: day)
        let isFuture = store.isFuture(day, for: pet)
        let history = store.completions(of: task.id).filter { $0.day != day }.prefix(8)

        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                IconTile(kind: task.kind, size: 50)
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.scheduleString)
                        .font(.bouba(.body, .semibold))
                    HStack(spacing: 6) {
                        // In orange, with its own icon, only when it has to happen on time. Leads the line.
                        if task.timeSensitive {
                            HStack(spacing: 4) {
                                Image("clock-alert")
                                Text("Time sensitive")
                            }
                            .foregroundStyle(Color.boubaOrangeText)
                            Text("·")
                                .foregroundStyle(Color.textSecondary)
                                .accessibilityHidden(true)
                        }
                        Text(Calendar.current.isDateInToday(day.date) ? "Today" : day.date.relativeDay)
                            .foregroundStyle(Color.textSecondary)
                    }
                    .font(.boubaSecondary(.subhead))
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                }
            }

            let amount = HiddenFeature.taskAmount ? store.mockTaskAmounts[task.id] ?? "" : ""
            if !amount.isEmpty || !task.instructions.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    if !amount.isEmpty {
                        KeyValueRow(symbol: "weight", label: "Amount", value: amount)
                    }
                    if !task.instructions.isEmpty {
                        KeyValueRow(symbol: "quote", label: "How to", value: task.instructions)
                    }
                }
                .staticCard()
            }

            let photos = HiddenFeature.taskPhotos ? store.mockTaskPhotos[task.id] ?? [] : []
            if !photos.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(photos.enumerated()), id: \.element.id) { i, photo in
                            Button {
                                lightbox = LightboxItem(photos: photos, index: i)
                            } label: {
                                PhotoView(photo: photo)
                                    .frame(width: 110, height: 110)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityLabel("Photo \(i + 1) of \(photos.count)")
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .photoLightbox($lightbox)
            }

            status(pet: pet, occurrence: occurrence, isFuture: isFuture)

            if !history.isEmpty {
                Text("Recent").font(.bouba(.title3)).padding(.top, 4)
                // Laid out like a feed: plain rows split by hairlines, no card.
                VStack(spacing: 0) {
                    ForEach(Array(history)) { c in
                        if c.id != history.first?.id { Hairline() }
                        CompletionRow(occurrence: c)
                            .padding(.vertical, 12)
                    }
                }
                .padding(.top, -8)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Who did it, or who's on it, and what you can do about it.
    @ViewBuilder
    private func status(pet: Pet, occurrence: TaskOccurrence?, isFuture: Bool) -> some View {
        let me = store.me?.id
        Group {
            if let occurrence, let by = occurrence.completedBy {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image("check-circle")
                            .foregroundStyle(Color.boubaGreen)
                            .symbolEffect(.bounce, options: .nonRepeating, value: completedPop)
                        Text("Done by \(by == me ? "you" : store.person(by)?.displayName ?? "someone")\(occurrence.completedAt.map { " at \($0.timeString)" } ?? "")")
                            .font(.bouba(.subhead, .semibold))
                            .foregroundStyle(Color.onGreenTint)
                        Spacer(minLength: 0)
                    }
                    if !occurrence.note.isEmpty {
                        Text(occurrence.note)
                            .font(.boubaSecondary(.callout))
                            .foregroundStyle(Color.onGreenTint)
                    }
                    MockCompletionDetailView(id: occurrence.id)
                    HStack(spacing: 8) {
                        if by == me {
                            Button(HiddenFeature.completionDetails ? "Add photo or note"
                                   : occurrence.note.isEmpty ? "Add a note" : "Edit note") { onWriteNote() }
                        }
                        if store.canUndo(occurrence, petID: pet.id) {
                            Button("Mark as not done") { confirmUndo = true }
                                // On the button, so the confirmation points at it rather than at the sheet.
                                .confirmationDialog("Mark \(task.title) as not done?", isPresented: $confirmUndo,
                                                    titleVisibility: .visible) {
                                    Button("Mark as not done", role: .destructive) {
                                        Task { await store.undoCompletion(task.id, on: day) }
                                    }
                                }
                        }
                    }
                    .font(.bouba(.footnote, .semibold))
                    .buttonStyle(.glass)
                }
                .padding(14)
                .background(Color.boubaGreen.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .matchedGeometryEffect(id: "complete", in: claimMorph)
                .transition(claimTransition)
            } else {
                VStack(spacing: 10) {
                    if let by = occurrence?.claimedBy {
                        HStack(spacing: 10) {
                            if let person = store.person(by) { InitialsAvatar(person: person, size: 28) }
                            Text(by == me ? "You're on it" : "\(store.person(by)?.displayName ?? "Someone")'s on it")
                                .font(.bouba(.subhead, .semibold))
                            Spacer(minLength: 0)
                            if by == me || store.isOwner(of: pet.id) {
                                Button(by == me ? "I can't anymore" : "Free it up") {
                                    Task { await store.release(task.id, on: day) }
                                }
                                .font(.bouba(.footnote, .semibold))
                                .buttonStyle(.glass)
                            }
                        }
                        .padding(14)
                        .background(Color.fieldFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .matchedGeometryEffect(id: "claim", in: claimMorph)
                        .transition(claimTransition)
                    } else {
                        // Claiming says "I'll do it", so nobody doubles up. Works for days ahead too.
                        Button {
                            Haptics.play(.boubaPrimary)
                            Task { await store.claim(task.id, on: day) }
                        } label: {
                            Label("I'll do it", image: "hand")
                        }
                        // As tall as Mark complete below it, with its text and icon size.
                        .buttonStyle(CardButtonStyle(minHeight: 67, font: .bouba(.title3)))
                        .matchedGeometryEffect(id: "claim", in: claimMorph)
                        .transition(claimTransition)
                    }
                    if !isFuture {
                        PrimaryButton(title: "Mark complete", icon: "check-circle") {
                            Task { await store.complete(task.id, on: day) }
                        }
                        .matchedGeometryEffect(id: "complete", in: claimMorph)
                        .transition(claimTransition)
                    }
                }
                // The claim lands before the server answers, so animate on the state itself: claiming,
                // "I can't anymore" and someone else picking it up all morph the same way.
                .animation(reduceMotion ? .boubaFade : .spring(duration: 0.35, bounce: 0), value: occurrence?.claimedBy)
            }
        }
        // Completing grows Mark complete into the green banner; Mark as not done shrinks it back.
        // Like claiming, the change lands before the server answers, so animate on the state itself.
        .animation(reduceMotion ? .boubaFade : .spring(duration: 0.4, bounce: 0), value: occurrence?.completedBy)
        .onChange(of: occurrence?.completedBy) { old, new in
            if old == nil, new != nil, !reduceMotion { completedPop += 1 }
        }
    }
}

struct CompletionRow: View {
    let occurrence: TaskOccurrence
    @Environment(AppStore.self) private var store

    var body: some View {
        let person = store.person(occurrence.completedBy)
        let name = occurrence.completedBy == store.me?.id ? "You" : person?.displayName ?? "Someone"
        let when = occurrence.completedAt ?? occurrence.day.date
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let person { InitialsAvatar(person: person, size: 36) } else { InitialsAvatar(name: name, size: 36) }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Text(name).font(.bouba(.callout, .semibold))) \(Text(when.shortAgo).font(.boubaSecondary(.callout)).foregroundStyle(Color.textTertiary))")
                    .accessibilityLabel("\(name), \(when.relativeDay) at \(when.timeString)")
                // Always two lines, so rows without a note don't leave a gap beside the avatar.
                Text(occurrence.note.isEmpty ? "\(when.relativeDay) at \(when.timeString)" : occurrence.note)
                    .font(.boubaSecondary(.callout))
                    .foregroundStyle(Color.textSecondary)
                MockCompletionDetailView(id: occurrence.id, photoSize: 72)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Task editor

/// Adds a task to a pet's routine, or edits one. Owners only.
struct TaskEditorSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private let taskID: TaskID?
    private let petID: PetID
    var onDelete: (() -> Void)? = nil

    @State private var kind: TaskKind
    @State private var title: String
    @State private var instructions: String
    @State private var time: Date
    @State private var photos: [Photo] = []
    @State private var loaded = false
    @State private var timeSensitive: Bool
    @State private var repeats: Repeats
    /// Weekly: ISO day, 1 = Monday. Kept while another choice is picked, so switching back restores it.
    @State private var weekday: Int
    /// One time: the day, in the pet's time zone.
    @State private var onceOn: LocalDate
    /// MOCK DATA: the amount ("1 cup"), saved to AppStore.mockTaskAmounts on this phone only.
    @State private var amount = ""
    @State private var confirmDelete = false

    init(task: CareTask?, petID: PetID, onDelete: (() -> Void)? = nil) {
        taskID = task?.id
        self.petID = petID
        self.onDelete = onDelete
        let kind = task?.kind ?? .food
        _kind = State(initialValue: kind == .unknown ? .custom : kind)
        _title = State(initialValue: task?.title ?? TaskKind.food.defaultTitle)
        _instructions = State(initialValue: task?.instructions ?? "")
        _time = State(initialValue: (task?.dueTime ?? TimeOfDay(hour: 9, minute: 0)).date)
        _timeSensitive = State(initialValue: task?.timeSensitive ?? false)
        let today = LocalDate(Date(), in: .current)
        _repeats = State(initialValue: task.map { $0.repeats == .unknown ? .daily : $0.repeats } ?? .daily)
        _weekday = State(initialValue: task?.weekday ?? today.isoWeekday)
        _onceOn = State(initialValue: task?.onceOn ?? today)
    }

    private var isNew: Bool { taskID == nil }
    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            SheetForm {
                FormCard("What kind of task?") {
                    // Rows of five with the outer icons on the card's edges, so the side inset
                    // matches the 14pt above and below (grid columns centered them further in).
                    VStack(spacing: 14) {
                        ForEach(Array(stride(from: 0, to: TaskKind.choices.count, by: 5)), id: \.self) { start in
                            HStack(spacing: 0) {
                                ForEach(Array(TaskKind.choices[start..<min(start + 5, TaskKind.choices.count)].enumerated()), id: \.element) { offset, choice in
                                    if offset > 0 { Spacer(minLength: 4) }
                                    kindButton(choice)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .boubaFeedback(.boubaSelect, trigger: kind)
                }

                FormCard("Time") {
                    MenuRow("Repeats", selection: $repeats) {
                        ForEach(Repeats.choices, id: \.self) { Text($0.label).tag($0) }
                    }
                    switch repeats {
                    case .weekly:
                        FormDivider()
                        weekdayRow
                    case .once:
                        FormDivider()
                        DatePicker("On", selection: onceDate, in: earliestOnceDate..., displayedComponents: .date)
                            .formRow()
                    case .daily, .unknown:
                        EmptyView()
                    }
                    FormDivider()
                    DatePicker("Complete at", selection: $time, displayedComponents: .hourAndMinute)
                        .formRow()
                    FormDivider()
                    Toggle(isOn: $timeSensitive) {
                        Label("Time sensitive", image: "clock-alert")
                    }
                    .tint(Color.toggleTint)
                    .formRow()
                }

                FormGroup("") {
                    TextField("Walk, Breakfast…", text: $title).labeledField("Name")
                }

                // MOCK DATA: only on saved tasks, since a new task's id comes from the server.
                if HiddenFeature.taskAmount, taskID != nil {
                    FormGroup("") {
                        TextField("1 cup, 30 min…", text: $amount).labeledField("Amount")
                    }
                }

                FormGroup("Instructions") {
                    TextField("How should this be done?", text: $instructions, axis: .vertical)
                        .lineLimit(3...8)
                        .fieldStyle()
                }

                // MOCK DATA: photos stay on this phone (AppStore.mockTaskPhotos), not in Supabase.
                // A new task's photos are attached once the server has given it an id.
                if HiddenFeature.taskPhotos {
                    FormGroup("Photos") {
                        EditablePhotoGrid(photos: $photos)
                    }
                }

                if let taskID {
                    CardRows {
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Text("Delete task")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .formRow()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(CardPressStyle())
                        .foregroundStyle(.red)
                        .confirmationDialog("Delete \u{201C}\(trimmedTitle)\u{201D}?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete task", role: .destructive) {
                                Task { await store.deleteTask(taskID) }
                                dismiss()
                                onDelete?()
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("It comes off the routine for everyone.")
                        }
                    }
                }
            }
            .onAppear {
                // A new task's weekday and date start on the day being looked at, if it's not past.
                if isNew, !loaded {
                    let day = max(store.day, petToday)
                    weekday = day.isoWeekday
                    onceOn = day
                    loaded = true
                }
                guard !loaded, let taskID else { return }
                photos = store.mockTaskPhotos[taskID] ?? []
                amount = store.mockTaskAmounts[taskID] ?? ""
                loaded = true
            }
            .navigationTitle(isNew ? "New task" : "Edit task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", icon: "cross") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", icon: "check", action: save)
                        .disabled(trimmedTitle.isEmpty)
                        // A sheet's primary action is brand orange, like PrimaryButton.
                        .tint(Color.boubaOrange)
                }
            }
        }
    }

    private var petToday: LocalDate {
        (store.pets.first { $0.id == petID } ?? store.pet).today
    }

    /// The one-time day as a Date for the picker: midnight on this phone, read back the same way.
    private var onceDate: Binding<Date> {
        Binding { onceOn.date } set: { onceOn = LocalDate($0, in: .current) }
    }

    /// No picking a past day, unless the task was already set to one.
    private var earliestOnceDate: Date { min(onceOn, petToday).date }

    /// One letter per day, in this phone's week order. Picks one day.
    private var weekdayRow: some View {
        HStack(spacing: 0) {
            ForEach(Array(Repeats.weekdaysInOrder.enumerated()), id: \.element) { offset, day in
                if offset > 0 { Spacer(minLength: 2) }
                let isSelected = weekday == day
                Button { weekday = day } label: {
                    Text(Repeats.weekdayLetter(day))
                        .font(.bouba(.subhead, .semibold))
                        .foregroundStyle(isSelected ? Color.boubaOrangeText : Color.textSecondary)
                        .frame(width: 38, height: 38)
                        .background(isSelected ? AnyShapeStyle(Color.boubaOrange.opacity(0.14)) : AnyShapeStyle(Color.fieldFill),
                                    in: Circle())
                        .overlay { Circle().strokeBorder(Color.boubaOrange, lineWidth: 1.5).opacity(isSelected ? 1 : 0) }
                        .instantSelection()
                        .contentShape(Circle())
                }
                .buttonStyle(InstantSelectStyle())
                .accessibilityLabel(Repeats.weekdayName(day))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .boubaFeedback(.boubaSelect, trigger: weekday)
    }

    private func kindButton(_ choice: TaskKind) -> some View {
        Button {
            if title.isEmpty || title == kind.defaultTitle {
                title = choice.defaultTitle
            }
            kind = choice
        } label: {
            VStack(spacing: 6) {
                IconTile(kind: choice, size: 44)
                    .opacity(kind == choice ? 1 : 0.35)
                    // The selected type gets a small black check, ringed in white
                    // so it stands off the colored tile.
                    .overlay(alignment: .bottomTrailing) {
                        if kind == choice {
                            Image("check-circle")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.ink)
                                .padding(1.5)
                                .background(Color.surface, in: Circle())
                                .offset(x: 5, y: 5)
                                .instantSelection()
                        }
                    }
                    .selectionPop(kind == choice)
                Text(choice.label)
                    .font(.bouba(.caption))
                    .foregroundStyle(kind == choice ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            // Every item is the icon's width, so the two rows line up in columns.
            .frame(width: 44)
        }
        .buttonStyle(InstantSelectStyle())
    }

    private func save() {
        let task = Backend.NewTask(kind: kind, title: trimmedTitle,
                                   instructions: instructions.trimmingCharacters(in: .whitespacesAndNewlines),
                                   dueTime: TimeOfDay(time), timeSensitive: timeSensitive, repeats: repeats,
                                   weekday: weekday, onceOn: onceOn)
        if let taskID {
            if HiddenFeature.taskPhotos { store.mockTaskPhotos[taskID] = photos.isEmpty ? nil : photos }
            if HiddenFeature.taskAmount {
                let amount = amount.trimmingCharacters(in: .whitespacesAndNewlines)
                store.mockTaskAmounts[taskID] = amount.isEmpty ? nil : amount
            }
            Task { await store.updateTask(taskID, task) }
        } else {
            let photos = HiddenFeature.taskPhotos ? photos : []
            Task {
                if let id = await store.addTask(to: petID, task), !photos.isEmpty {
                    store.mockTaskPhotos[id] = photos
                }
            }
        }
        dismiss()
    }
}

// MARK: - Note on a completion

/// A note on something you completed, like "Ate it all" or "Pulled a lot today".
struct CompletionNoteSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let taskID: TaskID
    let day: LocalDate

    @State private var note = ""
    @State private var loaded = false
    @FocusState private var focused: Bool
    /// MOCK DATA: a quick answer and photo, saved to AppStore.mockCompletionDetails on this phone only.
    @State private var option: String?
    @State private var photos: [Photo] = []

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("How did it go?").font(.bouba(.body, .semibold))
                if HiddenFeature.completionDetails {
                    completionDetails
                }
                TextField("Anything worth sharing?", text: $note, axis: .vertical).font(.alloInput)
                    .lineLimit(3...8)
                    .focused($focused)
                    .fieldStyle()
                Spacer()
            }
            .padding(20)
            }
            .navigationTitle(store.task(taskID)?.title ?? "Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", icon: "cross") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", icon: "check") {
                        if HiddenFeature.completionDetails {
                            let id = OccurrenceID(taskID: taskID, day: day)
                            store.mockCompletionDetails[id] = option == nil && photos.isEmpty ? nil
                                : MockCompletionDetail(option: option, photo: photos.first)
                        }
                        Task { await store.setNote(note, on: taskID, day: day) }
                        dismiss()
                    }
                    .tint(Color.boubaOrange)
                }
            }
            .onAppear {
                guard !loaded else { return }
                note = store.occurrence(taskID, on: day)?.note ?? ""
                if let detail = store.mockCompletionDetails[OccurrenceID(taskID: taskID, day: day)] {
                    option = detail.option
                    photos = detail.photo.map { [$0] } ?? []
                }
                loaded = true
                // The keyboard would cover the answers and photo, so only focus the note on its own.
                focused = !HiddenFeature.completionDetails
            }
        }
        .presentationDetents(HiddenFeature.completionDetails ? [.large] : [.medium])
    }

    /// MOCK DATA: the task's quick answers as chips, then one photo.
    @ViewBuilder private var completionDetails: some View {
        if let options = store.task(taskID)?.kind.quickOptions, !options.isEmpty {
            FlowLayout {
                ForEach(options, id: \.self) { o in
                    Chip(label: o, isSelected: option == o) { option = option == o ? nil : o }
                }
            }
        }
        EditablePhotoGrid(photos: $photos, maxCount: 1, emptyTitle: "Add a photo")
            .padding(.vertical, 6)
    }
}
