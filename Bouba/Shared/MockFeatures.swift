import SwiftUI

// MARK: - Features with no backend yet
//
// MOCK DATA ONLY. These features were designed before the app was wired to Supabase, and the
// backend has nowhere to keep them yet. They run on this phone only: nothing here is sent to
// Supabase, so it's gone on relaunch (unless noted) and nobody else sees it. To wire one up, give
// it a column or table in the backend and replace the `mock…` store property it reads.

// MARK: Vet permission

/// MOCK DATA: what a caretaker may do if the pet seems unwell. Kept in `AppStore.mockVetPermissions`.
enum VetPermission: String, CaseIterable, Identifiable {
    case anytime, callFirst, emergencyOnly
    var id: String { rawValue }
    var label: String {
        switch self {
        case .anytime: return "Take to the vet anytime"
        case .callFirst: return "Call me first"
        case .emergencyOnly: return "Emergencies only"
        }
    }
    var detail: String {
        switch self {
        case .anytime: return "You don't need to ask before taking them in."
        case .callFirst: return "Reach the owner before any vet visit."
        case .emergencyOnly: return "Only go without asking if it's urgent."
        }
    }
    var symbol: String {
        switch self {
        case .anytime: return "shield-check"
        case .callFirst: return "phone-ringing"
        case .emergencyOnly: return "siren"
        }
    }
}

/// Every vet permission as its own selectable card, in onboarding and the pet's edit sheet.
struct VetPermissionPicker: View {
    @Binding var selection: VetPermission

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(VetPermission.allCases) { p in
                SelectionCard(isSelected: selection == p, radius: 18, padding: 14) {
                    selection = p
                } content: {
                    HStack(spacing: 14) {
                        Image(p.symbol)
                            .font(.system(size: 20))
                            .foregroundStyle(Color.boubaOrange)
                            .frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.label).font(.bouba(.callout, .semibold)).foregroundStyle(.primary)
                            Text(p.detail).font(.boubaSecondary(.subhead)).foregroundStyle(Color.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                    }
                }
            }
            .boubaFeedback(.boubaSelect, trigger: selection)
        }
    }
}

/// The pet's vet permission as a card: icon, the choice, and what it means. On the emergency info
/// and Meet the pet screens.
struct VetPermissionCard: View {
    let permission: VetPermission

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(permission.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.boubaGreen)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(permission.label).font(.bouba(.subhead, .semibold))
                    Text(permission.detail).font(.boubaSecondary(.subhead))
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.boubaGreen.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: Pet updates

/// MOCK DATA: a caretaker's photo-and-mood update. Kept in `AppStore.mockUpdates`; nobody else gets it.
struct MockPetUpdate: Identifiable {
    let id = UUID()
    var petID: PetID
    var date: Date
    var by: String
    /// Who posted it, for the avatar. Nil means you.
    var personID: PersonID? = nil
    var text: String = ""
    var mood: String? = nil
    var photos: [Photo] = []

    static let moods = ["Happy", "Sleepy", "Ate well", "Playful", "Missing you", "Seems off"]

    static func moodSymbol(_ mood: String) -> String {
        switch mood {
        case "Happy": return "smiley"
        case "Sleepy": return "moon-zz"
        case "Ate well": return "bowl"
        case "Playful": return "ball"
        case "Missing you": return "heart"
        case "Seems off": return "thermometer"
        default: return "sparkles"
        }
    }
}

struct PostUpdateSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var photos: [Photo] = []
    @State private var text = ""
    @State private var mood: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {

                    EditablePhotoGrid(photos: $photos, maxCount: 6, emptyTitle: "Add photos of \(store.pet.name)")

                    VStack(alignment: .leading, spacing: 10) {
                        Text("How's \(store.pet.name) doing?").font(.bouba(.body, .semibold))
                        FlowLayout {
                            ForEach(MockPetUpdate.moods, id: \.self) { m in
                                Chip(label: m, symbol: MockPetUpdate.moodSymbol(m), isSelected: mood == m) { mood = mood == m ? nil : m }
                            }
                        }
                    }

                    TextField("Write a quick note…", text: $text, axis: .vertical)
                        .lineLimit(3...6)
                        .fieldStyle()
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("New update")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", icon: "cross") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Post", icon: "paper-plane") {
                        store.mockUpdates.append(MockPetUpdate(petID: store.pet.id, date: Date(), by: store.myName,
                                                               text: text, mood: mood, photos: photos))
                        dismiss()
                    }
                    .disabled(photos.isEmpty && text.isEmpty && mood == nil)
                    .tint(Color.boubaOrange)
                }
            }
        }
    }
}

// MARK: Hidden until the backend has them

/// Every feature that's in the code but has no backend yet, the same way the Supabase merge hid what
/// it had nowhere to keep. All start off, so the app shows only what Supabase stores. In development
/// builds, the debug panel's Hidden features section turns them on (kept across launches); in any
/// other build they're always off. A feature that's on runs as mock data on this phone only (gone on
/// relaunch, nobody else sees it). Each says what the backend needs.
enum HiddenFeature {
    /// "If [pet] seems unwell, a caretaker can…". Needs a column on `pets`.
    static var vetPermission: Bool { isOn(.vetPermission) }
    /// Reference photos on tasks, with the full-screen viewer. Needs photo paths on `care_tasks`.
    static var taskPhotos: Bool { isOn(.taskPhotos) }
    /// A task's amount ("1 cup"). Needs a column on `care_tasks`.
    static var taskAmount: Bool { isOn(.taskAmount) }
    /// Emergency contacts besides the owners (a neighbor, a backup sitter), added from the pet's edit
    /// sheet and shown with call and text buttons on Emergency info. Needs a contacts table.
    static var emergencyContacts: Bool { isOn(.emergencyContacts) }
    /// A quick answer ("Ate it all", "30 min") and a photo when completing a task, beside the note
    /// (the note itself is saved to Supabase). Needs answer and photo columns on occurrences.
    static var completionDetails: Bool { isOn(.completionDetails) }
    /// Sitters' dates: picked when inviting, shown on the care team and the Activity month calendar.
    /// Needs start and end dates on a sitter's relation.
    static var sitterStays: Bool { isOn(.sitterStays) }
    /// What an owner asks of a sitter: task-done alerts, photo updates, checking in and out, and
    /// whether they can edit tasks or see Getting in. Needs columns on a relation, and the app to
    /// act on them.
    static var sitterSettings: Bool { isOn(.sitterSettings) }
    /// Shared and per-pet Getting in details (address, door code, Wi-Fi). Needs a home access table
    /// with tight permissions.
    static var homeAccess: Bool { isOn(.homeAccess) }
    /// "Post an update" from the + menu (owners) or the paper-plane button (sitters). With it off,
    /// the + adds a task in one tap and sitters get no button. Needs an updates table and delivery.
    static var postUpdates: Bool { isOn(.postUpdates) }
    /// "Already have care notes?" in pet creation. Needs something that reads a real note.
    static var noteScanner: Bool { isOn(.noteScanner) }
    /// The bell in the Activity header and its sheet: other people's completions and posted updates,
    /// with an unread dot. With it on, the bell takes the emergency button's place (emergency info
    /// stays in the pet drawer). Needs push notifications and a read state per person.
    static var notifications: Bool { isOn(.notifications) }
    /// Changing your number from Edit profile. The backend refuses this on purpose (an invite to the
    /// new number would need merging), so it may never come back in this form.
    static var phoneChange: Bool { isOn(.phoneChange) }

    /// One switch, as the debug panel lists it.
    enum Key: String, CaseIterable, Identifiable {
        case vetPermission
        case taskPhotos
        case taskAmount
        case emergencyContacts
        case completionDetails
        case sitterStays
        case sitterSettings
        case homeAccess
        case postUpdates
        case noteScanner
        case notifications
        case phoneChange

        var id: String { rawValue }

        var title: String {
            switch self {
            case .vetPermission: return "Vet permission"
            case .taskPhotos: return "Task photos"
            case .taskAmount: return "Task amount"
            case .emergencyContacts: return "Emergency contacts"
            case .completionDetails: return "Completion details"
            case .sitterStays: return "Sitter dates"
            case .sitterSettings: return "Sitter settings"
            case .homeAccess: return "Getting in"
            case .postUpdates: return "Post an update"
            case .noteScanner: return "Note scanner"
            case .notifications: return "Notifications"
            case .phoneChange: return "Change phone number"
            }
        }

        var detail: String {
            switch self {
            case .vetPermission: return "\"If [pet] seems unwell, a caretaker can…\""
            case .taskPhotos: return "Reference photos on tasks, with a full-screen viewer."
            case .taskAmount: return "An amount (\"1 cup\") on saved tasks."
            case .emergencyContacts: return "Contacts besides the owners, from the pet's edit sheet."
            case .completionDetails: return "A quick answer and photo when completing a task."
            case .sitterStays: return "When inviting a sitter, and bands on the month calendar."
            case .sitterSettings: return "Updates and permissions for a sitter."
            case .homeAccess: return "Address, door code and Wi-Fi on the Me tab and each pet."
            case .postUpdates: return "The + menu and the sitters' paper-plane button."
            case .noteScanner: return "\"Already have care notes?\" in pet creation."
            case .notifications: return "The bell replaces the emergency button in the header."
            case .phoneChange: return "In Edit profile. The backend refuses this on purpose."
            }
        }
    }

    static func isOn(_ key: Key) -> Bool {
        #if DEBUG
        return HiddenFeatureSwitches.shared.isOn(key)
        #else
        return false
        #endif
    }
}

/// The hidden feature switches that are on, saved in UserDefaults so they survive a relaunch.
/// Observable, so screens update as soon as a switch changes. Only read in development builds.
@Observable
final class HiddenFeatureSwitches {
    nonisolated(unsafe) static let shared = HiddenFeatureSwitches()
    private static let storageKey = "debug.hiddenFeatures"

    private(set) var enabled: Set<HiddenFeature.Key>

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.storageKey) ?? []
        enabled = Set(saved.compactMap(HiddenFeature.Key.init(rawValue:)))
    }

    func isOn(_ key: HiddenFeature.Key) -> Bool { enabled.contains(key) }

    func set(_ key: HiddenFeature.Key, _ on: Bool) {
        if on { enabled.insert(key) } else { enabled.remove(key) }
        save()
    }

    func turnAllOn() {
        enabled = Set(HiddenFeature.Key.allCases)
        save()
    }

    func turnAllOff() {
        enabled = []
        save()
    }

    private func save() {
        UserDefaults.standard.set(enabled.map(\.rawValue).sorted(), forKey: Self.storageKey)
    }
}

// MARK: Getting in (home access)

/// MOCK DATA: how a caretaker gets in. The shared set lives in `AppStore.mockSharedHome` (edited on
/// the Me tab); each pet keeps only the fields it changes in `AppStore.mockPetHomes`, and an empty
/// field falls back to the shared one. Holds door codes and Wi-Fi passwords, so the real version
/// needs careful permissions in the backend.
struct HomeAccess: Equatable {
    var address = ""
    var entry = ""
    var code = ""
    var wifiName = ""
    var wifiPassword = ""
    var notes = ""

    private static let fields: [WritableKeyPath<HomeAccess, String>] =
        [\.address, \.entry, \.code, \.wifiName, \.wifiPassword, \.notes]

    var isEmpty: Bool { Self.fields.allSatisfy { self[keyPath: $0].isEmpty } }

    /// This pet's details with any field it leaves empty taken from `base`.
    func filled(from base: HomeAccess) -> HomeAccess {
        var result = self
        for f in Self.fields where result[keyPath: f].isEmpty { result[keyPath: f] = base[keyPath: f] }
        return result
    }

    /// Only the fields that differ from `base`, so fields matching it keep following it.
    func overrides(relativeTo base: HomeAccess) -> HomeAccess {
        var result = HomeAccess()
        for f in Self.fields {
            let value = self[keyPath: f].trimmingCharacters(in: .whitespacesAndNewlines)
            if value != base[keyPath: f] { result[keyPath: f] = value }
        }
        return result
    }

    var trimmed: HomeAccess {
        var result = self
        for f in Self.fields { result[keyPath: f] = result[keyPath: f].trimmingCharacters(in: .whitespacesAndNewlines) }
        return result
    }
}

/// The filled-in Getting in details as rows, for a pet's profile or the shared set on the Me tab.
struct HomeAccessRows: View {
    let home: HomeAccess

    var body: some View {
        if !home.address.isEmpty {
            KeyValueRow(symbol: "map-pin", label: "Address", value: home.address, copyable: true)
        }
        if !home.entry.isEmpty {
            KeyValueRow(symbol: "door-closed", label: "Entry", value: home.entry)
        }
        if !home.code.isEmpty {
            KeyValueRow(symbol: "lock", label: "Lockbox code", value: home.code, secret: true)
        }
        if !home.wifiName.isEmpty {
            KeyValueRow(symbol: "wifi", label: "Wi-Fi", value: home.wifiName)
        }
        if !home.wifiPassword.isEmpty {
            KeyValueRow(symbol: "key", label: "Wi-Fi password", value: home.wifiPassword, secret: true, copyable: true)
        }
        if !home.notes.isEmpty {
            KeyValueRow(symbol: "note", label: "Notes", value: home.notes)
        }
    }
}

/// The Getting in form fields, shared by a pet's edit sheet and the Me tab's shared details.
struct HomeAccessFields: View {
    @Binding var home: HomeAccess

    var body: some View {
        TextField("Street, apartment", text: $home.address, axis: .vertical)
            .textContentType(.fullStreetAddress)
            .labeledField("Address")
        TextField("Buzzer, side door…", text: $home.entry, axis: .vertical).labeledField("How to get in")
        TextField("Code", text: $home.code)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .labeledField("Door or lockbox code")
        TextField("Network", text: $home.wifiName)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .labeledField("Wi-Fi name")
        TextField("Password", text: $home.wifiPassword)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .labeledField("Wi-Fi password")
        TextField("Alarm, parking, trash day…", text: $home.notes, axis: .vertical).labeledField("Other notes")
    }
}

/// Edits the Getting in details shared by every pet. Pets that changed a field keep their own value.
struct EditSharedHomeSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft = HomeAccess()
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            SheetForm {
                FormGroup("", footer: Text("Every pet uses these unless you've changed a field on that pet's profile.")) {
                    HomeAccessFields(home: $draft)
                }
            }
            .navigationTitle("Getting in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", icon: "cross") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", icon: "check") {
                        // Pets store only the fields they changed, so every other field picks up the new value.
                        store.mockSharedHome = draft.trimmed
                        dismiss()
                    }
                    .tint(Color.boubaOrange)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                draft = store.mockSharedHome
            }
        }
    }
}

// MARK: Sitter stays

/// MOCK DATA: the days a sitter looks after a pet. Kept in `AppStore.mockStays` by pet and the
/// sitter's number (an invite doesn't return a person id). Shown as bands on the Activity month
/// calendar. The backend's relations have no dates, so sitters still have access every day.
struct MockStay: Equatable {
    var start: Date
    var end: Date

    static var `default`: MockStay { MockStay(start: Date().startOfDay, end: Date().startOfDay.adding(days: 3)) }

    func contains(_ day: Date) -> Bool {
        day.startOfDay >= start.startOfDay && day.startOfDay <= end.startOfDay
    }

    var summary: String { "\(start.shortDay) – \(end.shortDay)" }
}

/// "Only for certain dates" with a range calendar under it, for a sitter's invite or their sheet.
struct StayDatesCard: View {
    @Binding var stay: MockStay?

    var body: some View {
        FormGroup("When") {
            CardRows {
                Toggle("Only for certain dates", isOn: Binding(
                    get: { stay != nil },
                    set: { on in withAnimation(.boubaMoveOrFade) { stay = on ? (stay ?? .default) : nil } }))
                    .font(.bouba(.callout, .semibold))
                    .tint(Color.toggleTint)
                    .formRow()
                if stay != nil {
                    FormDivider()
                    RangeCalendar(start: Binding(get: { stay?.start ?? Date() }, set: { stay?.start = $0 }),
                                  end: Binding(get: { stay?.end ?? Date() }, set: { stay?.end = $0 }),
                                  filled: false)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
            }
        }
    }
}

// MARK: Pet color

/// MOCK DATA: avatar colors picked when adding a pet or on Edit profile, as an index into `Pet.palette`, on this
/// phone only, so they're gone on relaunch and nobody else sees them. Needs a column on `pets`.
enum MockPetColors {
    nonisolated(unsafe) static var picked: [PetID: Int] = [:]
}

// MARK: Completion details

/// MOCK DATA: a quick answer and a photo on a completion. Kept in `AppStore.mockCompletionDetails`.
struct MockCompletionDetail {
    var option: String?
    var photo: Photo?
}

extension TaskKind {
    /// One-tap answers a caretaker can attach when completing.
    var quickOptions: [String] {
        switch self {
        case .food: return ["Ate it all", "Ate some", "Didn't eat"]
        case .water: return ["Refilled", "Cleaned bowl"]
        case .medication: return ["Given", "Hidden in food", "Refused"]
        case .bathroom: return ["Pee", "Poop", "Both", "Nothing"]
        case .walk: return ["15 min", "30 min", "45 min", "1 hr"]
        case .play: return ["10 min", "20 min", "30 min"]
        case .litter: return ["Scooped", "Full change"]
        case .treat: return ["1 treat", "2 treats"]
        case .grooming: return ["Brushed", "Nails", "Bath"]
        case .custom, .unknown: return []
        }
    }
}

/// The quick answer and photo of a completion, if any, for the task sheet and the history rows.
struct MockCompletionDetailView: View {
    @Environment(AppStore.self) private var store
    let id: OccurrenceID
    var photoSize: CGFloat = 120
    @State private var lightbox: LightboxItem?

    var body: some View {
        if HiddenFeature.completionDetails, let detail = store.mockCompletionDetails[id],
           detail.option != nil || detail.photo != nil {
            VStack(alignment: .leading, spacing: 8) {
                if let option = detail.option {
                    Tag(text: option, color: .ink, fillOpacity: 0.06)
                }
                if let photo = detail.photo {
                    Button { lightbox = LightboxItem(photos: [photo], index: 0) } label: {
                        PhotoView(photo: photo)
                            .frame(width: photoSize, height: photoSize)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Photo")
                }
            }
            .photoLightbox($lightbox)
        }
    }
}

// MARK: Emergency contacts

/// MOCK DATA: someone to call if the owners can't be reached (a neighbor, a backup sitter). Kept in
/// `AppStore.mockContacts`. The pet's owners already show on Emergency info from Supabase.
struct MockContact: Identifiable {
    let id = UUID()
    var name: String
    var relation: String
    var phone: String
}

func smsURL(_ phone: String) -> URL? {
    URL(string: "sms:\(phone.filter(\.isNumber))")
}

/// The Emergency contacts card on Emergency info, with text and call buttons.
struct EmergencyContactsCard: View {
    @Environment(AppStore.self) private var store
    let petID: PetID

    var body: some View {
        let contacts = store.mockContacts[petID] ?? []
        if HiddenFeature.emergencyContacts, !contacts.isEmpty {
            InfoCard(title: "Emergency contacts") {
                ForEach(contacts) { contact in
                    HStack(spacing: 12) {
                        InitialsAvatar(name: contact.name, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(contact.name).font(.bouba(.callout, .semibold))
                            Text(contact.relation)
                                .font(.boubaSecondary(.callout))
                                .foregroundStyle(Color.textSecondary)
                        }
                        Spacer()
                        HStack(spacing: 8) {
                            contactButton("message", label: "Text \(contact.name)", url: smsURL(contact.phone))
                            contactButton("phone", label: "Call \(contact.name)", url: telURL(contact.phone))
                        }
                    }
                }
            }
        }
    }

    /// A round gray button that texts or calls a contact. The number itself stays off screen.
    @ViewBuilder
    private func contactButton(_ icon: String, label: String, url: URL?) -> some View {
        if let url {
            Link(destination: url) {
                Image(icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: 44, height: 44)
                    .background(Color.fieldFill, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(label)
        }
    }
}

// MARK: Sitter settings

enum PhotoFrequency: String, CaseIterable, Identifiable {
    case none, daily, everyVisit, lots
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "Not needed"
        case .daily: return "Once a day"
        case .everyVisit: return "Every visit"
        case .lots: return "As many as possible!"
        }
    }
}

/// MOCK DATA: what an owner asks of a sitter. Kept in `AppStore.mockSitterSettings` by pet and the
/// sitter's number. Nothing acts on these yet.
struct MockSitterSettings: Equatable {
    var notifyOnComplete = true
    var photoFrequency: PhotoFrequency = .daily
    var checkInOut = false
    var canEditTasks = false
    var showHomeAccess = true
}

/// "Updates you'd like" and "Permissions" for a sitter's invite or their sheet.
struct SitterSettingsCards: View {
    @Binding var settings: MockSitterSettings

    var body: some View {
        FormCard("Updates you'd like") {
            Toggle("Notify me when tasks are done", isOn: $settings.notifyOnComplete)
                .tint(Color.toggleTint).formRow()
            FormDivider()
            MenuRow("Photo updates", selection: $settings.photoFrequency) {
                ForEach(PhotoFrequency.allCases) { Text($0.label).tag($0) }
            }
            FormDivider()
            Toggle("Check in & out of visits", isOn: $settings.checkInOut)
                .tint(Color.toggleTint).formRow()
        }
        FormGroup("Permissions") {
            CardRows {
                Toggle("Can add & edit tasks", isOn: $settings.canEditTasks)
                    .tint(Color.toggleTint).formRow()
                FormDivider()
                Toggle("Show home access details", isOn: $settings.showHomeAccess)
                    .tint(Color.toggleTint).formRow()
            }
        }
    }
}

// MARK: Notifications

/// MOCK DATA: one line in the notifications sheet, built on this phone from other people's
/// completions (real, from Supabase) and posted updates (mock). Nothing is pushed.
struct MockNotification: Identifiable {
    let id: String
    var date: Date
    var symbol: String
    var color: Color
    var title: String
    var body: String
    var actor: Person?
    var mood: String?
    var photos: [Photo] = []
}

struct NotificationsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var lightbox: LightboxItem?
    /// When the sheet opened, so the dots stay while it's open and clear once it's closed.
    @State private var seenBefore = Date.distantPast

    var body: some View {
        let notifications = store.mockNotifications
        NavigationStack {
            Group {
                if notifications.isEmpty {
                    // Built by hand: ContentUnavailableView restyles its icon and drops the badge.
                    VStack(spacing: 16) {
                        // A bell with a green check in its bottom right corner, cut out of the
                        // bell by a ring in the sheet's color.
                        Image("bell")
                            .font(.system(size: 52))
                            .foregroundStyle(Color.textTertiary)
                            .overlay(alignment: .bottomTrailing) {
                                Image("check-circle")
                                    .font(.system(size: 22))
                                    .foregroundStyle(Color.boubaGreen)
                                    .padding(3)
                                    .background(Color.surface, in: Circle())
                                    .offset(x: 8, y: 5)
                            }
                            .accessibilityHidden(true)
                        Text("You're all caught up")
                            .font(.bouba(.title3, .semibold))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(notifications) { n in
                        row(n, isNew: n.date > seenBefore)
                            .padding(.vertical, 2)
                            .listRowSeparator(n.id == notifications.first?.id ? .hidden : .automatic, edges: .top)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", icon: "cross") { dismiss() }
                }
            }
            .photoLightbox($lightbox)
            .onAppear { seenBefore = store.mockNotificationsSeenAt }
            .onDisappear { store.mockNotificationsSeenAt = Date() }
        }
        .presentationDetents([.large])
    }

    /// Action icon and avatar side by side; the text sits under the avatar.
    private func row(_ n: MockNotification, isNew: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(n.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(n.color)
                .frame(width: 36, height: 36)
                .background(n.color.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                if let actor = n.actor {
                    InitialsAvatar(person: actor, size: 36).accessibilityHidden(true)
                }
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Text(n.title).font(.bouba(.callout, .semibold))) \(Text(n.date.shortAgo).font(.boubaSecondary(.callout)).foregroundStyle(Color.textTertiary))")
                            .accessibilityLabel("\(isNew ? "New, " : "")\(n.title), \(n.date.relativeDay) at \(n.date.timeString)")
                        if !n.body.isEmpty {
                            Text(n.body).font(.boubaSecondary(.callout)).foregroundStyle(Color.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if isNew {
                        Circle()
                            .fill(Color.boubaOrange)
                            .frame(width: 8, height: 8)
                            .padding(.top, 7)
                            .accessibilityHidden(true)
                    }
                }
                if let mood = n.mood {
                    Tag(text: mood, color: .ink, symbol: MockPetUpdate.moodSymbol(mood), fillOpacity: 0.06)
                        .accessibilityLabel("Mood: \(mood)")
                }
                if !n.photos.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(Array(n.photos.enumerated()), id: \.element.id) { i, photo in
                                Button { lightbox = LightboxItem(photos: n.photos, index: i) } label: {
                                    PhotoView(photo: photo)
                                        .frame(width: 96, height: 96)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(PressableStyle())
                                .accessibilityLabel("Photo \(i + 1) of \(n.photos.count)")
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The pet edit sheet's Emergency contacts: each one with a remove button, then fields to add one.
struct EmergencyContactsFields: View {
    @Binding var contacts: [MockContact]
    @State private var name = ""
    @State private var relation = ""
    @State private var phone = ""

    var body: some View {
        FormGroup("Emergency contacts") {
            ForEach(contacts) { contact in
                HStack(spacing: 12) {
                    InitialsAvatar(name: contact.name, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(contact.name).font(.bouba(.callout, .semibold))
                        Text([contact.relation, contact.phone].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.boubaSecondary(.subhead))
                            .foregroundStyle(Color.textSecondary)
                    }
                    Spacer()
                    Button {
                        withAnimation(.boubaMoveOrFade) { contacts.removeAll { $0.id == contact.id } }
                    } label: {
                        Image("cross-circle").font(.system(size: 18)).foregroundStyle(Color.textTertiary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Remove \(contact.name)")
                }
            }
            TextField("Name", text: $name).textContentType(.name).fieldStyle()
            TextField("Neighbor, dog walker…", text: $relation).fieldStyle()
            TextField("Phone", text: $phone).keyboardType(.phonePad).textContentType(.telephoneNumber).fieldStyle()
            Button("Add contact", action: add)
                .font(.bouba(.callout, .semibold))
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || phone.filter(\.isNumber).isEmpty)
        }
    }

    private func add() {
        withAnimation(.boubaMoveOrFade) {
            contacts.append(MockContact(name: name.trimmingCharacters(in: .whitespaces),
                                        relation: relation.trimmingCharacters(in: .whitespaces),
                                        phone: phone.trimmingCharacters(in: .whitespaces)))
        }
        name = ""; relation = ""; phone = ""
    }
}
