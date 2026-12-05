import SwiftUI
import Observation

/// App state, backed by Supabase. Everything shown is what the database returned on the last
/// load; a change anyone makes to a pet you can see reloads it. Your own changes show at once and
/// are put back if the database refuses them.
@MainActor
@Observable
final class AppStore {
    private let backend = Backend.shared

    // MARK: Session

    enum Phase {
        /// Finding out whether a session is stored, and loading it.
        case launching
        case signedOut
        case signedIn
    }

    private(set) var phase: Phase = .launching
    /// The signed-in account's number, E.164.
    private(set) var accountPhone: String?
    /// Set when the first load after signing in failed, so the app can offer to retry.
    private(set) var loadError: String?

    // MARK: Data

    private(set) var pets: [Pet] = []
    private(set) var relations: [PetRelation] = []
    private(set) var people: [PersonID: Person] = [:]
    private(set) var tasks: [CareTask] = []
    private(set) var occurrences: [OccurrenceID: TaskOccurrence] = [:]
    private(set) var invites: [Invite] = []
    private(set) var hasLoaded = false

    /// MOCK DATA: reference photos on tasks, kept in memory on this phone only. Not saved to
    /// Supabase, so they're lost on relaunch and nobody else sees them. Replace with stored
    /// photo paths on the task once the backend has a place for them.
    var mockTaskPhotos: [TaskID: [Photo]] = [:]
    /// MOCK DATA: each pet's vet permission (see `VetPermission`), on this phone only. Not saved to
    /// Supabase: the pets table has no column for it yet, so nobody else sees it and it's lost on relaunch.
    var mockVetPermissions: [PetID: VetPermission] = [:]
    /// MOCK DATA: a new number confirmed from Edit profile, on this phone only. Sign-in still uses the
    /// account's real number, since the backend can't change it yet. Lost on relaunch.
    var mockPhone: PhoneNumber?
    /// MOCK DATA: updates posted from the add menu, on this phone only. Nobody else receives them.
    var mockUpdates: [MockPetUpdate] = []
    /// MOCK DATA: the Getting in details every pet starts from, edited on the Me tab. On this phone
    /// only: there's no table for home access yet, so caretakers don't see it.
    var mockSharedHome = HomeAccess()
    /// MOCK DATA: the Getting in fields each pet changes from the shared set, on this phone only.
    var mockPetHomes: [PetID: HomeAccess] = [:]
    /// MOCK DATA: sitters' dates, by pet and the sitter's number (E.164), on this phone only. The
    /// backend has no dates on a relation, so access isn't limited to them.
    var mockStays: [PetID: [String: MockStay]] = [:]

    /// MOCK DATA: quick answers and photos on completions, on this phone only.
    var mockCompletionDetails: [OccurrenceID: MockCompletionDetail] = [:]
    /// MOCK DATA: tasks' amounts ("1 cup"), on this phone only.
    var mockTaskAmounts: [TaskID: String] = [:]
    /// MOCK DATA: each pet's emergency contacts, on this phone only. The creator is added first.
    var mockContacts: [PetID: [MockContact]] = [:]
    /// MOCK DATA: what an owner asks of each sitter, by pet and the sitter's number, on this phone only.
    var mockSitterSettings: [PetID: [String: MockSitterSettings]] = [:]
    /// MOCK DATA: when the notifications sheet was last closed, for the unread dots. On this phone only.
    var mockNotificationsSeenAt = Date()
    /// MOCK DATA: completions on days before today, shown in a task's history and in notifications. On
    /// this phone only: the backend only records completions by you, now, on days the task existed.
    /// Never used for today or later, so they can't stand in for a real completion, and nothing can be
    /// undone or noted on them.
    var mockPastCompletions: [OccurrenceID: TaskOccurrence] = [:]
    /// MOCK DATA: people who aren't on the backend, such as the sample sitter credited with past completions.
    var mockPeople: [PersonID: Person] = [:]

    /// MOCK DATA: the current pet's notifications, newest first. Other people's completions come from
    /// Supabase; updates are the ones posted on this phone. People only hear about what others do,
    /// so on one phone the updates are your own, as a preview.
    var mockNotifications: [MockNotification] {
        let petID = pet.id
        let myID = me?.id
        let taskIDs = Set(tasks.filter { $0.petID == petID }.map(\.id))
        let done: [MockNotification] = (Array(occurrences.values) + mockPastCompletions.values).compactMap { o in
            guard taskIDs.contains(o.taskID), let at = o.completedAt, let by = o.completedBy, by != myID,
                  let task = task(o.taskID) else { return nil }
            let who = person(by)
            return MockNotification(id: "done-\(o.taskID)-\(o.day)", date: at, symbol: task.kind.symbol,
                                    color: task.kind.color, title: "\(who?.displayName ?? "Someone") did \(task.title)",
                                    body: o.note, actor: who)
        }
        let posted: [MockNotification] = mockUpdates.filter { $0.petID == petID }.map { u in
            MockNotification(id: u.id.uuidString, date: u.date, symbol: "paper-plane", color: .pink,
                             title: "\(u.by) posted an update", body: u.text, actor: person(u.personID) ?? me,
                             mood: u.mood, photos: u.photos)
        }
        return (done + posted).sorted { $0.date > $1.date }
    }

    var hasUnreadMockNotifications: Bool {
        mockNotifications.contains { $0.date > mockNotificationsSeenAt }
    }

    /// MOCK DATA: a pet's Getting in details, its own fields over the shared ones.
    func mockHome(for pet: PetID) -> HomeAccess {
        (mockPetHomes[pet] ?? HomeAccess()).filled(from: mockSharedHome)
    }

    /// MOCK DATA: a team member's dates on a pet, if any were set.
    func mockStay(of member: Member, on pet: PetID) -> MockStay? {
        guard HiddenFeature.sitterStays, member.role == .sitter, let phone = member.person.phone?.e164 else { return nil }
        return mockStays[pet]?[phone]
    }

    // MARK: Screens

    /// False while someone without a pet is still signing up. The app opens once it's set, so
    /// finishing onboarding can slide it away to reveal the app underneath.
    var finishedOnboarding = false
    /// A pet just joined, to meet from the root during onboarding.
    var meetPetID: PetID?
    /// The pet just created, so Activity can welcome it with a celebratory toast once.
    var newlyAddedPetID: PetID?
    /// A sentence to show when something didn't save.
    var alertMessage: String?

    /// Light, dark or follow the system; set on the Me tab. Saved, so it survives relaunch.
    var appearance: AppAppearance = AppAppearance(rawValue: UserDefaults.standard.string(forKey: AppAppearance.storageKey) ?? "") ?? .system {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: AppAppearance.storageKey) }
    }
    /// Grid or list for the Activity page's tasks; set on the Me tab. Saved, so it survives relaunch.
    var activityLayout: ActivityLayout = ActivityLayout(rawValue: UserDefaults.standard.string(forKey: ActivityLayout.storageKey) ?? "") ?? .grid {
        didSet { UserDefaults.standard.set(activityLayout.rawValue, forKey: ActivityLayout.storageKey) }
    }
    /// The pets drawer, slid out from under the app on the left.
    var showingPetDrawer = false
    /// The main tab bar's selection: 0 Activity, 1 the pet's profile, 2 Me.
    var selectedTab = 0
    /// Bumped when the current tab is tapped again; that tab's page scrolls back to the top.
    var tabReselect: (tab: Int, count: Int) = (0, 0)
    /// True while Activity's date pill is open as a calendar, so the tab bar can dim along with the page.
    var activityCalendarOpen = false

    // MARK: Debug

    var showingDebugPanel = false
    /// Activity's glass header (avatar, date pill with calendar) instead of the original one with the
    /// pet's name and the week strip. Flipped from the debug panel; kept across launches.
    var useNewActivityHeader = UserDefaults.standard.object(forKey: "debug.newActivityHeader") as? Bool ?? true {
        didSet { UserDefaults.standard.set(useNewActivityHeader, forKey: "debug.newActivityHeader") }
    }
    /// The orange button beside the tab bar, for owners to add a task.
    var showTabActionButton = UserDefaults.standard.object(forKey: "debug.tabActionButton") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showTabActionButton, forKey: "debug.tabActionButton") }
    }

    var selectedPetID: PetID? {
        didSet { UserDefaults.standard.set(selectedPetID?.description, forKey: Self.selectedPetKey) }
    }
    private static let selectedPetKey = "selectedPetID"

    var selectedDate: Date = Date().startOfDay
    /// Which edge the day's content slides in from: later days come from the right, earlier from the left.
    private(set) var dateSlideEdge: Edge = .trailing

    /// Pick a day from the week strip. When the slide direction flips, the outgoing day needs one
    /// update with the new direction before it leaves, so the date changes on the next tick.
    func selectDate(_ day: Date) {
        guard !Calendar.current.isDate(day, inSameDayAs: selectedDate) else { return }
        let edge: Edge = day > selectedDate ? .trailing : .leading
        if edge == dateSlideEdge {
            selectedDate = day
        } else {
            dateSlideEdge = edge
            Task { @MainActor in self.selectedDate = day }
        }
    }

    init() {
        selectedPetID = UserDefaults.standard.string(forKey: Self.selectedPetKey).flatMap(PetID.init(uuidString:))
        Task { await followAccount() }
    }

    // MARK: Derived

    var isSignedIn: Bool { phase == .signedIn }

    /// You. Nil only before the first load, or if your row couldn't be read.
    var me: Person? {
        guard let accountPhone else { return nil }
        return people.values.first { $0.phone?.e164 == accountPhone }
    }

    var myName: String { me?.name ?? "" }

    /// The selected pet. The app is only shown while there's at least one.
    var pet: Pet {
        pets.first { $0.id == selectedPetID } ?? pets.first ?? Self.placeholderPet
    }

    /// Stands in for a pet during the moment a removed pet's screen is going away.
    private static let placeholderPet = Pet(
        id: PetID(), name: "", species: .other, breed: "", bornOn: LocalDate(year: 2020, month: 1, day: 1),
        size: .medium, timeZone: TimeZone.current.identifier, photoPath: nil, mustNotEat: [], medical: "",
        notes: [], vetClinic: "", vetPhone: "", vetAddress: "", createdAt: Date())

    /// The selected day, as a day for the selected pet.
    var day: LocalDate { Pet.day(for: selectedDate) }

    func relation(_ person: PersonID?, on pet: PetID) -> PetRelation? {
        guard let person else { return nil }
        return relations.first { $0.petID == pet && $0.personID == person }
    }

    func isOwner(of pet: PetID) -> Bool {
        guard let rel = relation(me?.id, on: pet) else { return false }
        return rel.role == .owner && rel.isJoined
    }

    /// Whether you own the selected pet.
    var isOwner: Bool { isOwner(of: pet.id) }

    func person(_ id: PersonID?) -> Person? { id.flatMap { people[$0] ?? mockPeople[$0] } }

    /// Who's on the pet's team: owners, then sitters, then invites, oldest first in each.
    func team(of pet: PetID) -> [Member] {
        relations
            .filter { $0.petID == pet }
            .compactMap { rel in people[rel.personID].map { Member(relation: rel, person: $0) } }
            .sorted { a, b in
                func rank(_ m: Member) -> Int { !m.isJoined ? 2 : (m.role == .owner ? 0 : 1) }
                return (rank(a), a.relation.createdAt) < (rank(b), b.relation.createdAt)
            }
    }

    /// The pet's first owner, for "Brian's Goldendoodle".
    func ownerName(of pet: PetID) -> String? {
        team(of: pet).first { $0.role == .owner && $0.isJoined }?.person.displayName
    }

    /// The pet's routine on a day, by due time.
    func routine(of pet: Pet, on day: LocalDate) -> [CareTask] {
        tasks.filter { $0.petID == pet.id }.routine(on: day, in: pet.zone)
    }

    func task(_ id: TaskID) -> CareTask? { tasks.first { $0.id == id } }

    func occurrence(_ task: TaskID, on day: LocalDate) -> TaskOccurrence? {
        occurrences[OccurrenceID(taskID: task, day: day)]
    }

    /// The task's completions, newest first, with any mock past ones (a real one wins on the same day).
    func completions(of task: TaskID) -> [TaskOccurrence] {
        let real = occurrences.values.filter { $0.taskID == task && $0.completedBy != nil }
        let realDays = Set(real.map(\.day))
        let mock = mockPastCompletions.values.filter { $0.taskID == task && !realDays.contains($0.day) }
        return (real + mock).sorted { $0.day > $1.day }
    }

    /// Whether you can undo a completion: the person who did it, or an owner.
    func canUndo(_ occurrence: TaskOccurrence, petID: PetID) -> Bool {
        occurrence.completedBy == me?.id || isOwner(of: petID)
    }

    /// The task is late: more than 30 minutes past due and not done.
    func isLate(_ task: CareTask, on day: LocalDate, of pet: Pet) -> Bool {
        guard occurrence(task.id, on: day)?.completedBy == nil else { return false }
        return task.due(on: day, in: pet.zone).adding(minutes: 30) < Date()
    }

    func isFuture(_ day: LocalDate, for pet: Pet) -> Bool { day > pet.today }

    // MARK: Signing in

    private var changesTask: Task<Void, Never>?

    private func followAccount() async {
        for await phone in backend.accountChanges() {
            if let phone {
                guard phone != accountPhone else { continue }   // a token refresh
                accountPhone = phone
                startFollowingChanges()
                await reload()
                if phase == .launching {
                    // A stored session: open where they left off.
                    finishedOnboarding = canSkipOnboarding
                }
                phase = .signedIn
            } else {
                signedOut()
            }
        }
    }

    func sendCode(to phone: PhoneNumber) async throws {
        try await self.backend.sendCode(to: phone)
    }

    /// Signs in. Returns once your pets and invites are loaded.
    func verify(_ phone: PhoneNumber, code: String) async throws {
        try await self.backend.verify(phone, code: code)
        // The session arrives on the account stream; wait for its first load.
        while !(isSignedIn && (hasLoaded || loadError != nil)) {
            try await Task.sleep(for: .milliseconds(50))
        }
        if !hasLoaded { throw BackendError(code: "offline") }
    }

    /// Someone signing back in with a name and pets can skip onboarding and go straight to their pets.
    var canSkipOnboarding: Bool { !pets.isEmpty && !myName.isEmpty }

    func signOut() async {
        await backend.signOut()
        signedOut()
    }

    private func signedOut() {
        changesTask?.cancel()
        changesTask = nil
        accountPhone = nil
        pets = []; relations = []; people = [:]; tasks = []; occurrences = [:]; invites = []
        hasLoaded = false
        loadError = nil
        finishedOnboarding = false
        meetPetID = nil
        newlyAddedPetID = nil
        selectedDate = Date().startOfDay
        selectedTab = 0
        showingPetDrawer = false
        activityCalendarOpen = false
        phase = .signedOut
    }

    // MARK: Loading

    private var isReloading = false
    private var reloadAgain = false
    /// Writes waiting on the database. A load that finishes meanwhile is set aside, since it may
    /// not include them yet; the last write to finish loads again.
    private var pendingWrites = 0

    private func startFollowingChanges() {
        changesTask?.cancel()
        changesTask = Task { [weak self] in
            guard let stream = self?.backend.changes() else { return }
            for await _ in stream {
                // A burst of changes (one write touches several rows) loads once.
                try? await Task.sleep(for: .milliseconds(250))
                await self?.reload()
            }
        }
    }

    /// Loads everything again. Calls made while a load is running fold into one more load.
    func reload() async {
        guard accountPhone != nil else { return }
        reloadAgain = true
        guard !isReloading else { return }
        isReloading = true
        defer { isReloading = false }
        while reloadAgain {
            reloadAgain = false
            do {
                let since = LocalDate(Date().adding(days: -60), in: .current)
                let snapshot = try await self.backend.snapshot(occurrencesSince: since)
                guard accountPhone != nil else { return }
                if pendingWrites == 0 { apply(snapshot) }
                loadError = nil
            } catch {
                if !hasLoaded { loadError = error.localizedDescription }
            }
        }
    }

    /// Back in front: catch up on anything missed, and listen again if the connection dropped.
    func becameActive() {
        guard isSignedIn else { return }
        startFollowingChanges()
        Task { await reload() }
    }

    func retryLoad() {
        loadError = nil
        Task { await reload() }
    }

    private func apply(_ s: Backend.Snapshot) {
        pets = s.pets
        relations = s.relations
        people = Dictionary(s.people.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        tasks = s.tasks
        occurrences = Dictionary(s.occurrences.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        invites = s.invites
        hasLoaded = true
        if !pets.contains(where: { $0.id == selectedPetID }) { selectedPetID = pets.first?.id }
        if pets.isEmpty { finishedOnboarding = false }
    }

    // MARK: Writing

    /// Runs one write: shows its result at once, asks the database, then loads what the
    /// database has. If the database refuses, the load puts things back and the reason is shown.
    @discardableResult
    private func write(_ show: () -> Void = {}, _ request: @escaping () async throws -> Void) async -> Bool {
        pendingWrites += 1
        show()
        var succeeded = true
        do {
            try await inOrder(request)
        } catch {
            succeeded = false
            if (error as? BackendError)?.code != "cancelled" {
                alertMessage = error.localizedDescription
            }
        }
        pendingWrites -= 1
        await reload()
        return succeeded
    }

    /// Like `write`, for screens that need to know why it failed (to keep a form open).
    private func attempt(_ request: @escaping () async throws -> Void) async throws {
        pendingWrites += 1
        do {
            try await inOrder(request)
        } catch {
            pendingWrites -= 1
            await reload()
            throw error
        }
        pendingWrites -= 1
        await reload()
    }

    /// The last write sent. Each write waits for the one before, so they reach the database in
    /// the order they were made (a note never arrives before the completion it's on).
    private var lastWrite: Task<Void, Never>?

    private func inOrder(_ request: @escaping () async throws -> Void) async throws {
        let previous = lastWrite
        let current = Task {
            await previous?.value
            try await request()
        }
        lastWrite = Task { _ = await current.result }
        try await current.value
    }

    // MARK: A task on a day

    private func setOccurrence(_ id: OccurrenceID, _ change: (inout TaskOccurrence) -> Void) {
        var occurrence = occurrences[id] ?? TaskOccurrence(taskID: id.taskID, day: id.day, claimedBy: nil,
                                                           claimedAt: nil, completedBy: nil, completedAt: nil, note: "")
        change(&occurrence)
        occurrences[id] = occurrence.claimedBy == nil && occurrence.completedBy == nil ? nil : occurrence
    }

    func complete(_ task: TaskID, on day: LocalDate) async {
        let id = OccurrenceID(taskID: task, day: day)
        await write {
            setOccurrence(id) { $0.completedBy = me?.id; $0.completedAt = Date() }
        } _: {
            try await self.backend.complete(id)
        }
    }

    func undoCompletion(_ task: TaskID, on day: LocalDate) async {
        let id = OccurrenceID(taskID: task, day: day)
        await write {
            setOccurrence(id) { $0.completedBy = nil; $0.completedAt = nil; $0.note = "" }
        } _: {
            try await self.backend.undoCompletion(id)
        }
    }

    func claim(_ task: TaskID, on day: LocalDate) async {
        let id = OccurrenceID(taskID: task, day: day)
        await write {
            setOccurrence(id) { $0.claimedBy = me?.id; $0.claimedAt = Date() }
        } _: {
            try await self.backend.claim(id)
        }
    }

    func release(_ task: TaskID, on day: LocalDate) async {
        let id = OccurrenceID(taskID: task, day: day)
        await write {
            setOccurrence(id) { $0.claimedBy = nil; $0.claimedAt = nil }
        } _: {
            try await self.backend.release(id)
        }
    }

    func setNote(_ note: String, on task: TaskID, day: LocalDate) async {
        let id = OccurrenceID(taskID: task, day: day)
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        await write {
            setOccurrence(id) { $0.note = note }
        } _: {
            try await self.backend.setNote(note, on: id)
        }
    }

    // MARK: Routine

    /// Returns the new task's id once the database has it (nil if it was refused), so things
    /// kept on this phone, like its photos, can be attached to it.
    @discardableResult
    func addTask(to pet: PetID, _ task: Backend.NewTask) async -> TaskID? {
        let before = Set(tasks.map(\.id))
        let added = await write {
            tasks.append(CareTask(id: TaskID(), petID: pet, kind: task.kind, title: task.title,
                                  instructions: task.instructions, dueTime: task.dueTime,
                                  createdAt: Date(), deletedAt: nil, timeSensitive: task.timeSensitive,
                                  repeats: task.repeats, weekday: task.repeats == .weekly ? task.weekday : nil,
                                  onceOn: task.repeats == .once ? task.onceOn : nil))
        } _: {
            try await self.backend.createTask(on: pet, task)
        }
        guard added else { return nil }
        return tasks.last { $0.petID == pet && !before.contains($0.id) && $0.kind == task.kind && $0.title == task.title }?.id
    }

    func updateTask(_ id: TaskID, _ task: Backend.NewTask) async {
        await write {
            if let i = tasks.firstIndex(where: { $0.id == id }) {
                tasks[i].kind = task.kind
                tasks[i].title = task.title
                tasks[i].instructions = task.instructions
                tasks[i].dueTime = task.dueTime
                tasks[i].timeSensitive = task.timeSensitive
                tasks[i].repeats = task.repeats
                tasks[i].weekday = task.repeats == .weekly ? task.weekday : nil
                tasks[i].onceOn = task.repeats == .once ? task.onceOn : nil
            }
        } _: {
            try await self.backend.updateTask(id, task)
        }
    }

    func deleteTask(_ id: TaskID) async {
        await write {
            tasks.removeAll { $0.id == id }
        } _: {
            try await self.backend.deleteTask(id)
        }
    }

    // MARK: Pets

    /// Creates a pet with you as its owner, then adds its photo. Throws if the pet wasn't created.
    func createPet(_ pet: Pet, routine: [Backend.NewTask], photo: UIImage?) async throws -> PetID {
        var id: PetID?
        try await attempt { id = try await self.backend.createPet(pet, routine: routine) }
        guard let id else { throw BackendError(code: "unknown") }
        if let photo, var created = pets.first(where: { $0.id == id }) {
            // The pet is saved either way; a photo that fails can be added from its profile.
            if let path = await uploadPhoto(photo, folder: "pets", owner: id.rawValue) {
                created.photoPath = path
                await write { try await self.backend.updatePet(created) }
            }
        }
        return id
    }

    /// Saves a pet's details, and a new photo if there is one. The old photo is deleted once the
    /// new one is saved.
    func updatePet(_ pet: Pet, photo: UIImage?) async {
        var pet = pet
        let oldPath = pets.first { $0.id == pet.id }?.photoPath
        if let photo {
            guard let path = await uploadPhoto(photo, folder: "pets", owner: pet.id.rawValue) else { return }
            pet.photoPath = path
        }
        let saved = await write {
            if let i = pets.firstIndex(where: { $0.id == pet.id }) { pets[i] = pet }
        } _: {
            try await self.backend.updatePet(pet)
        }
        if saved, let oldPath, oldPath != pet.photoPath { await backend.removePhotos([oldPath]) }
    }

    func deletePet(_ id: PetID) async {
        let photos = await backend.photoPaths(folder: "pets", owner: id.rawValue)
        let deleted = await write {
            pets.removeAll { $0.id == id }
            if selectedPetID == id { selectedPetID = pets.first?.id }
            if pets.isEmpty { finishedOnboarding = false }
        } _: {
            try await self.backend.deletePet(id)
        }
        if deleted { await backend.removePhotos(photos) }
    }

    // MARK: Care team

    /// Invites a number to a pet. Throws so the invite form can stay open and say why.
    func invite(to pet: PetID, phone: PhoneNumber, name: String, role: Role) async throws {
        try await attempt {
            try await self.backend.invite(to: pet, phone: phone, name: name.trimmingCharacters(in: .whitespaces), role: role)
        }
    }

    /// Joins a pet you were invited to. Returns false if it didn't work (the reason is shown).
    func accept(_ invite: Invite) async -> Bool {
        let joined = await write {
            invites.removeAll { $0.id == invite.id }
        } _: {
            try await self.backend.acceptInvite(to: invite.petID)
        }
        if joined { selectedPetID = invite.petID }
        return joined
    }

    func decline(_ invite: Invite) async {
        guard let me = me?.id else { return }
        await write {
            invites.removeAll { $0.id == invite.id }
        } _: {
            try await self.backend.removeMember(me, from: invite.petID)
        }
    }

    func setRole(_ role: Role, of person: PersonID, on pet: PetID) async {
        await write {
            if let i = relations.firstIndex(where: { $0.petID == pet && $0.personID == person }) {
                relations[i].role = role
            }
        } _: {
            try await self.backend.setRole(role, of: person, on: pet)
        }
    }

    /// Takes someone off a pet's team, or withdraws their invite. Removing yourself leaves the pet.
    @discardableResult
    func remove(_ person: PersonID, from pet: PetID) async -> Bool {
        await write {
            relations.removeAll { $0.petID == pet && $0.personID == person }
            if person == me?.id {
                pets.removeAll { $0.id == pet }
                if selectedPetID == pet { selectedPetID = pets.first?.id }
                if pets.isEmpty { finishedOnboarding = false }
            }
        } _: {
            try await self.backend.removeMember(person, from: pet)
        }
    }

    // MARK: You

    /// Saves your name, and a new photo if there is one. Throws so the form can stay open.
    func updateProfile(name: String, photo: UIImage?) async throws {
        guard let me else { throw BackendError(code: "not_signed_in") }
        var path = me.photoPath
        if let photo {
            guard let uploaded = await uploadPhoto(photo, folder: "people", owner: me.id.rawValue) else {
                throw BackendError(code: "offline")
            }
            path = uploaded
        }
        try await attempt { try await self.backend.updateProfile(name: name.trimmingCharacters(in: .whitespaces), photoPath: path) }
        if let old = me.photoPath, old != path { await backend.removePhotos([old]) }
    }

    /// Deletes your account: pets only you own go with it, and you leave the rest.
    func deleteAccount() async {
        guard let me else { return }
        // Photos aren't deleted with the rows, so collect the ones that are about to be orphaned.
        let soleOwned = pets.filter { pet in
            isOwner(of: pet.id) && !team(of: pet.id).contains { $0.id != me.id && $0.role == .owner && $0.isJoined }
        }
        var photos = await backend.photoPaths(folder: "people", owner: me.id.rawValue)
        for pet in soleOwned { photos += await backend.photoPaths(folder: "pets", owner: pet.id.rawValue) }
        do {
            try await self.backend.deleteAccount()
            await backend.removePhotos(photos)
            await signOut()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    // MARK: Photos

    /// Shrinks and uploads a photo, and caches it so it shows without downloading. Nil (with the
    /// reason shown) if it didn't upload.
    private func uploadPhoto(_ image: UIImage, folder: String, owner: UUID) async -> String? {
        let resized = image.resized(maxSide: 1200)
        guard let jpeg = resized.jpegData(compressionQuality: 0.8) else { return nil }
        do {
            let path = try await self.backend.upload(jpeg, folder: folder, owner: owner)
            PhotoCache.shared.store(resized, for: path)
            return path
        } catch {
            alertMessage = error.localizedDescription
            return nil
        }
    }
}

// MARK: - Photo cache

/// Photos downloaded this session, by storage path. A path is never reused for another photo,
/// so a cached image never goes stale.
@MainActor
@Observable
final class PhotoCache {
    static let shared = PhotoCache()

    private(set) var images: [String: UIImage] = [:]
    @ObservationIgnored private var loading: Set<String> = []

    func store(_ image: UIImage, for path: String) { images[path] = image }

    func load(_ path: String) async {
        guard images[path] == nil, !loading.contains(path) else { return }
        loading.insert(path)
        defer { loading.remove(path) }
        if let data = try? await Backend.shared.download(path), let image = UIImage(data: data) {
            images[path] = image
        }
    }
}

extension UIImage {
    /// The image scaled down so its longer side is at most `maxSide` points, upright.
    func resized(maxSide: CGFloat) -> UIImage {
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
