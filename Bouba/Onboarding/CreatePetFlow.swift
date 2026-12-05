import SwiftUI
import PhotosUI

struct RoutineSuggestion: Identifiable {
    let id: String
    let kind: TaskKind
    let title: String
    let hour: Int
    let minute: Int
    let amount: String
    var selectedByDefault = true

    var time: TimeOfDay { TimeOfDay(hour: hour, minute: minute) }

    static func forSpecies(_ species: Species) -> [RoutineSuggestion] {
        switch species {
        case .dog:
            return [
                .init(id: "potty-am", kind: .bathroom, title: "Morning potty", hour: 7, minute: 30, amount: ""),
                .init(id: "breakfast", kind: .food, title: "Breakfast", hour: 8, minute: 0, amount: "1 cup"),
                .init(id: "walk", kind: .walk, title: "Walk", hour: 12, minute: 0, amount: "30 min"),
                .init(id: "potty-pm", kind: .bathroom, title: "Afternoon potty", hour: 17, minute: 0, amount: ""),
                .init(id: "dinner", kind: .food, title: "Dinner", hour: 18, minute: 0, amount: "1 cup"),
                .init(id: "water", kind: .water, title: "Fresh water", hour: 19, minute: 0, amount: "", selectedByDefault: false),
                .init(id: "potty-bed", kind: .bathroom, title: "Bedtime potty", hour: 21, minute: 0, amount: ""),
                .init(id: "play", kind: .play, title: "Play time", hour: 15, minute: 0, amount: "20 min", selectedByDefault: false),
                .init(id: "meds", kind: .medication, title: "Medication", hour: 8, minute: 0, amount: "", selectedByDefault: false),
            ]
        case .cat:
            return [
                .init(id: "breakfast", kind: .food, title: "Breakfast", hour: 8, minute: 0, amount: "½ can"),
                .init(id: "dinner", kind: .food, title: "Dinner", hour: 18, minute: 0, amount: "½ can"),
                .init(id: "water", kind: .water, title: "Fresh water", hour: 9, minute: 0, amount: ""),
                .init(id: "litter", kind: .litter, title: "Scoop litter", hour: 9, minute: 0, amount: ""),
                .init(id: "play", kind: .play, title: "Play time", hour: 19, minute: 0, amount: "15 min"),
                .init(id: "brush", kind: .grooming, title: "Brushing", hour: 20, minute: 0, amount: "", selectedByDefault: false),
                .init(id: "meds", kind: .medication, title: "Medication", hour: 8, minute: 0, amount: "", selectedByDefault: false),
            ]
        case .other, .unknown:
            return [
                .init(id: "feed", kind: .food, title: "Feed", hour: 8, minute: 0, amount: ""),
                .init(id: "water", kind: .water, title: "Fresh water", hour: 8, minute: 0, amount: ""),
                .init(id: "clean", kind: .custom, title: "Clean habitat", hour: 10, minute: 0, amount: "", selectedByDefault: false),
                .init(id: "play", kind: .play, title: "Play time", hour: 18, minute: 0, amount: "", selectedByDefault: false),
            ]
        }
    }
}

/// Friendly, mostly-tap pet profile setup (doc: "quick selections replacing typing").
struct CreatePetFlow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.onboardingSwipeBack) private var swipeBack
    var isSheet = false

    @State private var step = 0
    /// True while stepping back, so pages slide in from the left.
    @State private var goingBack = false
    /// How far the current page has been pulled right by the edge swipe.
    @State private var backDrag: CGFloat = 0
    @State private var backSwipe = BackSwipe()
    @State private var species: Species = .dog
    @State private var name = ""
    @State private var breed = ""
    @State private var age = 3
    /// The age field's text, kept apart from `age` so the field can be empty while typing.
    @State private var ageText = "3"
    /// Starts on medium; the size step has no Skip, so there's always a size to save.
    @State private var size: PetSize = .medium
    /// What's typed in the breed step's search field.
    @State private var breedQuery = ""
    @State private var photo: UIImage?
    /// MOCK DATA: the avatar color picked on the photo step, an index into `Pet.palette`
    /// Kept in MockPetColors on this phone once the pet exists, not in Supabase.
    @State private var avatarColor = 0
    @State private var showAvatarSheet = false
    @State private var routine: Set<String> = []
    @State private var vetName = ""
    @State private var vetPhone = ""
    /// MOCK DATA: saved to AppStore.mockVetPermissions once the pet exists, not to Supabase.
    @State private var permission: VetPermission = .anytime
    /// MOCK DATA: the note the owner "scanned", if any. Its answers fill in every step. Every scan
    /// returns the same sample (NoteScanResult.sample) until a backend reads real notes.
    @State private var scan: NoteScanResult?
    @State private var showCamera = false
    @State private var noteCardPressed = false
    @State private var showNotePhotos = false
    @State private var notePhotoItem: PhotosPickerItem?
    @State private var showNoteFiles = false
    @State private var showScanner = false
    @State private var invite = InviteForm()
    /// Set once the pet is saved, which happens on the invite step (an invite needs the pet).
    /// After that there's no going back to change what was saved.
    @State private var createdPetID: PetID?
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focusedField: Field?

    private enum Field { case name, breedSearch, age, inviteName }

    private let totalSteps = 10
    private enum StepID {
        static let avatar = 2, breed = 3, age = 4, size = 5, routine = 6, emergency = 7, invite = 8, share = 9
        /// Steps with Skip in the top right. Age and size start on a default instead.
        static let skippable: Set<Int> = [breed]
    }
    private var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "your pet" : trimmed
    }

    var body: some View {
        content
            // Flat cards here too when it opens as a sheet from the app.
            .environment(\.flatCards, true)
    }

    private var content: some View {
        VStack(spacing: 0) {
            ProgressView(value: Double(step + 1), total: Double(totalSteps))
                .tint(Color.boubaOrange)
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .animation(.boubaMoveOrFade, value: step)

            ScrollViewReader { proxy in
            ZStack {
                // Each step gets its own scroll view, so a new page always starts at the top
                // while the outgoing one leaves from wherever it was scrolled.
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        stepContent
                    }
                    .padding(24)
                    // A clearer gap under the progress bar.
                    .padding(.top, 12)
                    // Room to scroll the last field above the floating button while the keyboard is up.
                    .padding(.bottom, 72)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollEdgeEffectHidden(true, for: .bottom)
                .offset(x: backDrag)
                .id(step)
                .transition(reduceMotion ? .opacity
                            : .asymmetric(insertion: .move(edge: goingBack ? .leading : .trailing).combined(with: .opacity),
                                          removal: .move(edge: goingBack ? .trailing : .leading).combined(with: .opacity)))
            }
            // Keep the focused field clear of the keyboard and the floating button.
            .onChange(of: focusedField) { _, field in
                guard let field else { return }
                // Wait for the keyboard's own scroll adjustment, which would otherwise override this one.
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    withAnimation(.boubaMoveOrFade) { proxy.scrollTo(field, anchor: UnitPoint(x: 0.5, y: 0.2)) }
                }
            }
            }
        }
        // The button floats over the content, so fields scroll beneath it instead of being cut off by a band,
        // and rides on top of the keyboard. On the whole screen, as on OnboardingPage, so it measures the same.
        .onboardingFooter {
            PrimaryButton(title: primaryTitle, isLoading: saving) { advance() }
                .disabled(primaryDisabled)
        }
        .background(OnboardingBackground())
        .simultaneousGesture(edgeSwipeBack)
        .onboardingBar(back: back)
        // Past the first step this flow pages back itself, so the stack's own swipe stands aside.
        .onAppear { swipeBack?.innerBlocked = step > 0 || createdPetID != nil }
        .onChange(of: step) { _, step in swipeBack?.innerBlocked = step > 0 || createdPetID != nil }
        .task(id: step) {
            // The name step brings the keyboard up once its page has slid in, so you can type straight away.
            guard step == 1 else { return }
            try? await Task.sleep(for: .milliseconds(400))
            if step == 1 { focusedField = .name }
        }
        .onDisappear { swipeBack?.innerBlocked = false }
        .toolbar {
            if step == StepID.invite || StepID.skippable.contains(step) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Skip") { step == StepID.invite ? skipInvite() : skipStep() }
                        .font(.bouba(.callout, .semibold))
                        .tint(Color.primary)
                        .disabled(saving)
                }
            }
            if isSheet {
                // On the right, apart from Back, so closing the sheet is never mistaken for a step back.
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", icon: "cross") { dismiss() }
                        .tint(Color.primary)
                }
            }
        }
        .sheet(isPresented: $showAvatarSheet) {
            PetAvatarSheet(species: species, color: avatarColor) { image in
                photo = image
            } onColor: { color in
                // A color is shown on the pet's icon, so it takes the place of any photo.
                avatarColor = color
                photo = nil
            }
        }
        .onChange(of: species, initial: true) { _, _ in
            routine = Set(routineOptions.filter(\.selectedByDefault).map(\.id))
        }
        .onChange(of: invite) { error = nil }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { _ in startScan() }
                .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showNotePhotos, selection: $notePhotoItem, matching: .images)
        .onChange(of: notePhotoItem) { _, item in
            guard item != nil else { return }
            notePhotoItem = nil
            startScan()
        }
        .fileImporter(isPresented: $showNoteFiles, allowedContentTypes: [.image, .pdf, .plainText, .rtf]) { result in
            if case .success = result { startScan() }
        }
        .fullScreenCover(isPresented: $showScanner) {
            NoteScanView(onCancel: { showScanner = false }) { result in
                apply(result)
                showScanner = false
            }
        }
    }

    /// The routine options on the routine step: what the note said, or the usual ones for the species.
    private var routineOptions: [RoutineSuggestion] {
        if let scan, scan.species == species { return scan.routine }
        return RoutineSuggestion.forSpecies(species)
    }

    /// Opens the scanning screen once the picker has finished sliding away, so the two don't collide.
    private func startScan() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.45))
            showScanner = true
        }
    }

    /// Fills every step from the scanned note, then lands on the routine so the owner can check it.
    private func apply(_ result: NoteScanResult) {
        scan = result
        species = result.species
        routine = Set(result.routine.filter(\.selectedByDefault).map(\.id))
        name = result.name
        breed = result.breed
        setAge(result.age)
        if result.size != .unknown { size = result.size }
        vetName = result.vetName
        vetPhone = result.vetPhone
        permission = result.permission
        go(to: StepID.routine)
    }

    private var primaryTitle: String {
        switch step {
        case StepID.routine where scan?.species == species: return "Looks right"
        case StepID.invite: return "Send invite"
        case StepID.share: return "Done"
        default: return "Continue"
        }
    }

    private var primaryDisabled: Bool {
        switch step {
        case 1: return name.trimmingCharacters(in: .whitespaces).isEmpty
        case StepID.breed: return breed.isEmpty
        case StepID.age: return ageText.isEmpty
        case StepID.invite: return !invite.isComplete
        default: return false
        }
    }

    private func advance() {
        if step == StepID.invite {
            sendInvite()
            return
        }
        if step < totalSteps - 1 {
            if focusedField != nil {
                // Let the keyboard slide away first so the next page doesn't arrive under it.
                focusedField = nil
                let next = step + 1
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.3))
                    if step == next - 1 { go(to: next) }
                }
            } else {
                go(to: step + 1)
            }
        } else {
            finish()
        }
    }

    /// Skip on the breed step: leaves the breed out and moves on.
    private func skipStep() {
        breed = ""
        breedQuery = ""
        advance()
    }

    /// Back a step; from the first, back out of the flow. Once the pet is saved there's no going back to
    /// change it, and the sheet's first step has Cancel instead.
    private var back: OnboardingBack {
        if createdPetID != nil { return .none }
        if step > 0 { return .action { go(to: step - 1) } }
        return isSheet ? .none : .pop
    }

    /// Moves between steps. When the direction flips, the outgoing page needs one update with the
    /// new direction before it leaves, so the step changes on the next tick.
    private func go(to newStep: Int) {
        let back = newStep < step
        // The outgoing page leaves from wherever the swipe left it; the incoming one arrives straight.
        let change = { step = newStep; backDrag = 0 }
        backSwipe.settle = nil
        if back == goingBack {
            withAnimation(.snappy, change)
        } else {
            goingBack = back
            Task { @MainActor in withAnimation(.snappy, change) }
        }
    }

    // MARK: Edge swipe back

    /// Tracks one edge swipe, plus the spring-back after a cancelled one so it can be caught mid-flight.
    private struct BackSwipe {
        enum Phase { case idle, tracking, rejected }
        var phase = Phase.idle
        /// Where this drag started, so a new drag is spotted even if a cancelled one never ended.
        var origin: CGPoint?
        /// Page offset when the current drag began; non-zero when it caught a page that was settling.
        var base: CGFloat = 0
        /// The running spring-back: where it started and when.
        var settle: (from: CGFloat, start: Date)?

        static let spring = Spring.snappy

        /// Where the spring-back has the page right now.
        func settlingOffset(at now: Date = .now) -> CGFloat? {
            guard let settle else { return nil }
            let t = now.timeIntervalSince(settle.start)
            guard t < Self.spring.settlingDuration else { return nil }
            return Self.spring.value(fromValue: settle.from, toValue: 0, initialVelocity: 0, time: t)
        }
    }

    /// Hiding the system back button also turns off its edge swipe, so steps past the first get their own.
    /// The page follows the finger, and a page springing back can be grabbed again where it is.
    private var edgeSwipeBack: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                if backSwipe.origin != value.startLocation {
                    backSwipe.origin = value.startLocation
                    backSwipe.phase = .idle
                }
                if backSwipe.phase == .idle {
                    let horizontal = value.translation.width > abs(value.translation.height)
                    let caught = backSwipe.settlingOffset()
                    // Start at the left edge, or anywhere while the page is still springing back.
                    guard step > 0, createdPetID == nil, horizontal, caught != nil || value.startLocation.x < 32 else {
                        backSwipe.phase = .rejected
                        return
                    }
                    backSwipe.phase = .tracking
                    backSwipe.base = (caught ?? 0) - value.translation.width
                    backSwipe.settle = nil
                }
                guard backSwipe.phase == .tracking else { return }
                // A transaction without animation stops the spring-back and puts the page under the finger.
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    backDrag = max(backSwipe.base + value.translation.width, 0)
                }
            }
            .onEnded { value in
                defer { backSwipe.phase = .idle; backSwipe.origin = nil }
                guard backSwipe.phase == .tracking else { return }
                // A fast flick can deliver most of its movement only here, never through onChanged,
                // so judge by the final translation rather than the last offset drawn.
                let offset = max(backSwipe.base + value.translation.width, 0)
                // Far enough, or a short flick still moving right on release.
                if offset > 100 || (offset > 30 && value.velocity.width > 500) {
                    go(to: step - 1)
                } else {
                    backSwipe.settle = (backDrag, .now)
                    withAnimation(.spring(BackSwipe.spring)) { backDrag = 0 }
                }
            }
    }

    /// Saves the pet once: its details, starter routine and photo, with you as its owner.
    private func createPetIfNeeded() async throws -> PetID {
        if let createdPetID { return createdPetID }
        let suggestions = routineOptions.filter { routine.contains($0.id) }
        let pet = Pet(
            id: PetID(), name: name.trimmingCharacters(in: .whitespaces), species: species,
            breed: breed.trimmingCharacters(in: .whitespaces), bornOn: Pet.bornOn(yearsAgo: age), size: size,
            timeZone: TimeZone.current.identifier, photoPath: nil,
            mustNotEat: scan?.species == species ? scan?.mustNotEat ?? [] : [],
            medical: scan?.species == species ? scan?.medical ?? "" : "", notes: [],
            vetClinic: vetName.trimmingCharacters(in: .whitespaces), vetPhone: vetPhone.trimmingCharacters(in: .whitespaces),
            vetAddress: "", createdAt: Date())
        let id = try await store.createPet(pet, routine: suggestions.map {
            // Medication usually has to be on time, so it starts time sensitive.
            Backend.NewTask(kind: $0.kind, title: $0.title, instructions: "", dueTime: $0.time,
                            timeSensitive: $0.kind == .medication)
        }, photo: photo)
        createdPetID = id
        MockPetColors.picked[id] = avatarColor
        if HiddenFeature.vetPermission { store.mockVetPermissions[id] = permission }
        return id
    }

    private func sendInvite() {
        guard let phone = invite.phone, !saving else { return }
        saving = true
        error = nil
        focusedField = nil
        Task {
            do {
                let id = try await createPetIfNeeded()
                try await store.invite(to: id, phone: phone, name: invite.trimmedName, role: invite.role)
                go(to: StepID.share)
            } catch {
                self.error = error.localizedDescription
                Haptics.play(.boubaError)
            }
            saving = false
        }
    }

    private func skipInvite() {
        guard !saving else { return }
        saving = true
        error = nil
        focusedField = nil
        Task {
            do {
                _ = try await createPetIfNeeded()
                finish()
            } catch {
                self.error = error.localizedDescription
                Haptics.play(.boubaError)
            }
            saving = false
        }
    }

    /// Opens the new pet in Activity, which welcomes it.
    private func finish() {
        guard let createdPetID else { return }
        store.selectedPetID = createdPetID
        store.selectedDate = Date().startOfDay
        store.selectedTab = 0
        store.newlyAddedPetID = createdPetID
        if isSheet {
            dismiss()
        } else {
            store.finishedOnboarding = true
        }
    }

    // MARK: Steps

    @ViewBuilder private var stepContent: some View {
        switch step {
        case 0: speciesStep
        case 1: nameStep
        case StepID.avatar: avatarStep
        case StepID.breed: breedStep
        case StepID.age: ageStep
        case StepID.size: sizeStep
        case StepID.routine: routineStep
        case StepID.emergency: emergencyStep
        case StepID.invite: inviteStep
        default: shareStep
        }
    }

    private func title(_ text: String, _ subtitle: String) -> some View {
        title(text, Text(subtitle))
    }

    private func title(_ text: String, _ subtitle: Text? = nil) -> some View {
        OnboardingTitle(Text(text), subtitle: subtitle)
    }

    private var speciesStep: some View {
        VStack(alignment: .leading, spacing: 24) {
            title("Who are we\ncaring for?")

            HStack(spacing: 12) {
                ForEach(Species.choices, id: \.self) { s in
                    Button {
                        // A breed belongs to one species, so switching clears it. Here rather than on any change,
                        // so a scanned note can set both together.
                        if species != s { breed = "" }
                        species = s
                    } label: {
                        VStack(spacing: 8) {
                            Image(s.symbol)
                                .font(.system(size: 38, weight: .semibold))
                                .foregroundStyle(species == s ? Color.boubaOrange : Color.textTertiary)
                                .frame(height: 50)
                            Text(s.label).font(.bouba(.body, .semibold))
                                // Dark orange when selected and gray otherwise, like the Appearance tiles on Me.
                                .foregroundStyle(species == s ? Color.boubaOrangeText : Color.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 22)
                        // White, with the Me tiles' light orange wash over it when selected.
                        .background {
                            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
                            shape.fill(Color.cardFill)
                                .overlay { if species == s { shape.fill(Color.boubaOrange.opacity(0.1)) } }
                        }
                        // Flat with a hairline, like the role cards on the welcome screen.
                        .overlay {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(species == s ? Color.boubaOrange : Color(.systemGray5), lineWidth: species == s ? 2.5 : 1)
                        }
                        // Colors and border snap; only the pop below animates.
                        .transaction { $0.animation = nil }
                    }
                    .buttonStyle(InstantSelectStyle())
                    .accessibilityAddTraits(species == s ? .isSelected : [])
                    .selectionPop(species == s)
                }
            }
            .boubaFeedback(.boubaSelect, trigger: species)

            if HiddenFeature.noteScanner {
            // The whole card opens the menu, which comes out of the chevron on the right, so the card stays in view.
            HeldPress(isPressed: noteCardPressed) { shown in
                HStack(alignment: .top, spacing: 14) {
                    ScanNoteIcon()
                        .font(.system(size: 24, weight: .semibold))
                        .frame(width: 32)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Already have care notes?").font(.bouba(.callout, .semibold)).foregroundStyle(.primary)
                        Text("Scan them and we'll fill this out for you").font(.boubaSecondary(.callout)).foregroundStyle(Color.textSecondary)
                    }
                    Spacer(minLength: 8)
                    Image("chevron-up-down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: Self.noteChevronWidth)
                        .frame(maxHeight: .infinity)
                }
                .card(padding: 14)
                .overlay {
                    AnchoredMenuButton(menu: noteSourcesMenu, isPressed: $noteCardPressed) { bounds in
                        CGPoint(x: bounds.maxX - 14 - Self.noteChevronWidth / 2, y: bounds.midY)
                    }
                    .accessibilityLabel("Already have care notes? Scan them and we'll fill this out for you")
                }
                .animation(.boubaPress) { $0.scaleEffect(shown ? 0.97 : 1) }
            }
            .environment(\.flatCards, false)
            }
        }
    }

    private static let noteChevronWidth: CGFloat = 18

    /// Where scanned care notes can come from, in the menu off the "Already have care notes?" card.
    private var noteSourcesMenu: UIMenu {
        func action(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> UIAction {
            UIAction(title: title, image: UIImage(named: icon)) { _ in run() }
        }
        var actions: [UIAction] = []
        if CameraPicker.isAvailable { actions.append(action("Take Photo", "camera-line") { showCamera = true }) }
        actions.append(action("Photo Library", "photos-line") { showNotePhotos = true })
        actions.append(action("Choose File", "note-line") { showNoteFiles = true })
        return UIMenu(title: "A photo of a handwritten note, a screenshot or a doc all work.", children: actions)
    }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: 24) {
            title("What's their name?")

            TextField("Name", text: $name)
                .textInputAutocapitalization(.words)
                .focused($focusedField, equals: .name)
                .submitLabel(.next)
                .onSubmit { if !primaryDisabled { advance() } }
                // Big like the phone number field, since it's the one thing this step asks for.
                .font(.bouba(.title3))
                .fieldStyle()
                .id(Field.name)
        }
    }

    private var avatarStep: some View {
        VStack(alignment: .leading, spacing: 32) {
            title("Add a photo of \(displayName)", "Or pick a different color")

            EditablePetAvatar(species: species, color: Pet.palette[avatarColor], photo: photo, size: 128) {
                showAvatarSheet = true
            }
            .padding(.top, 8)
        }
    }

    /// The breeds shown on the breed step: matches for the search, with a breed of their own added
    /// earlier at the top.
    private var breedResults: [String] {
        let query = breedQuery.trimmingCharacters(in: .whitespaces)
        let matches = Breeds.matching(query, for: species)
        guard !breed.isEmpty, !matches.contains(breed), query.isEmpty || breed.localizedStandardContains(query) else {
            return matches
        }
        return [breed] + matches
    }

    private var breedStep: some View {
        VStack(alignment: .leading, spacing: 24) {
            title("What breed is \(displayName)?")

            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    Image("search")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.textTertiary)
                    TextField("Search breeds", text: $breedQuery)
                        .focused($focusedField, equals: .breedSearch)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !breedQuery.isEmpty {
                        Button { breedQuery = "" } label: {
                            Image("cross-circle")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Color.textTertiary)
                        }
                        .accessibilityLabel("Clear search")
                    }
                }
                .fieldStyle()
                .id(Field.breedSearch)

                if breedResults.isEmpty {
                    BreedEmptyState {
                        breed = breedQuery.trimmingCharacters(in: .whitespaces)
                        breedQuery = ""
                        focusedField = nil
                    }
                    .padding(.top, 32)
                } else {
                    BreedList(breeds: breedResults, selected: breed) { breed = $0 }
                }
            }
        }
    }

    private var ageStep: some View {
        VStack(alignment: .leading, spacing: 24) {
            title("How old is \(displayName)?")

            HStack {
                ageButton("minus", label: "Decrease age") { setAge(age - 1) }
                Spacer()
                VStack(spacing: 6) {
                    // Tapping the number brings up the number pad.
                    TextField("0", text: $ageText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .font(.bouba(.largeTitle))
                        .focused($focusedField, equals: .age)
                        .frame(width: 88)
                        .padding(.vertical, 10)
                        .background(Color.fieldFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .id(Field.age)
                        .accessibilityLabel("Age in years")
                    Text(age == 1 ? "year" : "years").font(.boubaSecondary(.callout)).foregroundStyle(Color.textSecondary)
                }
                Spacer()
                ageButton("plus", label: "Increase age") { setAge(age + 1) }
            }
            .boubaFeedback(.boubaTick, trigger: age)
            .staticCard(padding: 14)
            .onChange(of: ageText) { _, text in
                // Digits only, up to 30.
                let digits = String(text.filter(\.isNumber).prefix(2))
                if let value = Int(digits), value > 30 {
                    ageText = "30"
                } else if digits != text {
                    ageText = digits
                } else if let value = Int(digits) {
                    age = value
                }
            }
        }
    }

    private func ageButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(icon).font(.system(size: 18, weight: .bold)).frame(width: 36, height: 36)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .tint(Color.primary)
        .accessibilityLabel(label)
    }

    private func setAge(_ value: Int) {
        age = min(max(value, 0), 30)
        ageText = String(age)
    }

    private var sizeStep: some View {
        VStack(alignment: .leading, spacing: 24) {
            title("How big is \(displayName)?")

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(PetSize.choices, id: \.self) { s in
                    Button {
                        size = s
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.label).font(.bouba(.body, .semibold))
                                .foregroundStyle(size == s ? Color.boubaOrangeText : Color.primary)
                            // A lighter step of the label's dark orange when selected.
                            Text(s.detail).font(.boubaSecondary(.subhead))
                                .foregroundStyle(size == s ? Color.boubaOrangeText.opacity(0.75) : Color.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        // White, with the Me tiles' light orange wash over it when selected.
                        .background {
                            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                            shape.fill(Color.cardFill)
                                .overlay { if size == s { shape.fill(Color.boubaOrange.opacity(0.1)) } }
                        }
                        // Flat with a hairline, like the role cards on the welcome screen.
                        .overlay {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(size == s ? Color.boubaOrange : Color(.systemGray5), lineWidth: size == s ? 2.5 : 1)
                        }
                        // Colors and border snap; only the pop below animates.
                        .transaction { $0.animation = nil }
                    }
                    .buttonStyle(InstantSelectStyle())
                    .accessibilityAddTraits(size == s ? .isSelected : [])
                    .selectionPop(size == s)
                }
            }
            .boubaFeedback(.boubaSelect, trigger: size)
        }
    }

    private var routineStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            if scan?.species == species {
                title("Did we get \(displayName)'s day right?", "We read this from your note. Tap to add or remove, and fine-tune times later.")
                scannedBanner
            } else {
                title("What does a typical day look like?", "Tap to add. You can fine-tune times and details later.")
            }

            VStack(spacing: 10) {
                ForEach(routineOptions) { s in
                    let isOn = routine.contains(s.id)
                    Button {
                        if isOn { routine.remove(s.id) } else { routine.insert(s.id) }
                    } label: {
                        HStack(spacing: 14) {
                            IconTile(kind: s.kind, size: 42)
                                .saturation(isOn ? 1 : 0)
                                .opacity(isOn ? 1 : 0.5)
                                .instantSelection()
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title).font(.bouba(.callout, .semibold)).foregroundStyle(.primary)
                                Text(s.time.timeString)
                                    .font(.boubaSecondary(.callout))
                                    .foregroundStyle(Color.textSecondary)
                            }
                            Spacer()
                            Image(isOn ? "check-circle" : "plus-circle")
                                .font(.system(size: 24))
                                .foregroundStyle(isOn ? Color.boubaOrange : Color(.systemGray3))
                                .instantSelection()
                        }
                        .card(padding: 12, radius: 18)
                    }
                    .buttonStyle(InstantSelectStyle())
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    .boubaFeedback(.boubaSelect, trigger: isOn)
                }
            }
        }
    }

    /// Tells the owner the rest of onboarding is filled in too, so they know to glance at it.
    private var scannedBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            ScanNoteIcon()
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 8) {
                Text("We also filled in \(displayName)'s profile and vet details from your note.")
                    .font(.boubaSecondary(.subhead))
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var emergencyStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            title("Just in case", Text("Caretakers can open this anytime from Emergency info on the Activity screen."))

            VStack(spacing: 10) {
                TextField("Vet clinic", text: $vetName).fieldStyle()
                TextField("Vet phone", text: $vetPhone).keyboardType(.phonePad).fieldStyle()
            }

            if HiddenFeature.vetPermission {
                VetPermissionPicker(selection: $permission)
            }
        }
    }

    // MARK: Invite

    private var inviteStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            title("Invite someone to help?", "Share \(displayName)'s care with a sitter or co-owner. You can always do this later.")

            VStack(spacing: 10) {
                TextField("Their name", text: $invite.name)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .focused($focusedField, equals: .inviteName)
                    .submitLabel(.done)
                    .fieldStyle()
                    .id(Field.inviteName)
                PhoneNumberField(text: $invite.phoneText)
                    .fieldStyle()
                if let message = error ?? (PhoneFormat.isHopeless(invite.phoneText)
                                           ? "Enter a 10-digit US number, or start with + and the country code." : nil) {
                    Text(message)
                        .font(.boubaSecondary(.footnote))
                        .foregroundStyle(error == nil ? Color.textSecondary : Color.dangerText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
            }

            VStack(spacing: 10) {
                ForEach([Role.sitter, .owner], id: \.self) { role in
                    SelectionCard(isSelected: invite.role == role, radius: 18, padding: 14) {
                        invite.role = role
                    } content: {
                        HStack(spacing: 14) {
                            Image(role.symbol)
                                .font(.system(size: 20))
                                .foregroundStyle(Color.boubaOrange)
                                .frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(role.inviteLabel).font(.bouba(.callout, .semibold)).foregroundStyle(.primary)
                                Text(role.detail).font(.boubaSecondary(.subhead)).foregroundStyle(Color.textSecondary)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                    }
                }
                .boubaFeedback(.boubaSelect, trigger: invite.role)
            }
        }
    }

    // MARK: Share

    private var shareStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            title("\(invite.trimmedName) is invited!",
                  "When they sign in to Bouba with \(invite.phone?.formatted ?? "their number"), they'll meet \(displayName) and see everything you've set up. Send them a text so they know.")

            if let phone = invite.phone {
                // Done below is the step's main action, so this one is glass.
                TextInviteButton(name: invite.trimmedName, phone: phone, petName: displayName, isPrimary: false)
            }
        }
    }
}

/// A gray note with a purple sparkle on its bottom right, saying the notes get read for you. Two icons
/// drawn on the same canvas and stacked, since one symbol takes one color. Sized by the font.
/// Stacked on their shared baseline: a symbol image is only as tall as its own drawing, so centering the
/// shorter sparkle on the note's frame pushed it up and off the note's cut.
private struct ScanNoteIcon: View {
    var body: some View {
        ZStack(alignment: Alignment(horizontal: .center, vertical: .firstTextBaseline)) {
            Image("note-sparkle")
                .foregroundStyle(Color.textTertiary)
            Image("note-sparkle-badge")
                .foregroundStyle(BoubaPalette.purple)
        }
        .accessibilityHidden(true)
    }
}
