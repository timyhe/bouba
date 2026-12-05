import Foundation
import Supabase

/// The one place the app talks to Supabase. Reads select the tables (Row Level Security limits
/// them to the signed-in person's pets); every write is one database function, called with `rpc`.
/// Nothing outside this file imports Supabase.
final class Backend: Sendable {
    static let shared = Backend()

    /// The dev project. The publishable key is meant to ship in the app; what it can do is
    /// limited by the database's policies and functions.
    private static let url = URL(string: "https://qlubjvzgxsgffqrkqrns.supabase.co")!
    private static let publishableKey = "sb_publishable_rDzPWqnxMR9kFF-uRZqQkg_I1vd0ilo"

    private let client = SupabaseClient(
        supabaseURL: Backend.url,
        supabaseKey: Backend.publishableKey,
        options: SupabaseClientOptions(
            db: .init(decoder: .database),
            // The stored session is used right away, so a signed-in launch never flashes the
            // welcome screen; an expired one is refreshed, or signed out if that fails.
            auth: .init(emitLocalSessionAsInitialSession: true)
        )
    )

    private var photos: StorageFileApi { client.storage.from("photos") }

    // MARK: Sign-in

    /// The signed-in account's phone number in E.164 form, or nil when signed out. The current
    /// state comes first, then every change.
    func accountChanges() -> AsyncStream<String?> {
        AsyncStream { continuation in
            let task = Task {
                for await (_, session) in client.auth.authStateChanges {
                    continuation.yield(session.map { "+" + ($0.user.phone ?? "").trimmingPlus })
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func sendCode(to phone: PhoneNumber) async throws {
        try await run { try await client.auth.signInWithOTP(phone: phone.e164) }
    }

    func verify(_ phone: PhoneNumber, code: String) async throws {
        try await run { _ = try await client.auth.verifyOTP(phone: phone.e164, token: code, type: .sms) }
    }

    func signOut() async {
        // Local sign-out still happens when the server can't be reached.
        try? await client.auth.signOut(scope: .local)
    }

    // MARK: Reads

    struct Snapshot {
        var pets: [Pet]
        var relations: [PetRelation]
        var people: [Person]
        var tasks: [CareTask]
        var occurrences: [TaskOccurrence]
        var invites: [Invite]
    }

    /// Everything the signed-in person can see. Occurrences are limited to recent days, which
    /// is all the app shows.
    func snapshot(occurrencesSince since: LocalDate) async throws -> Snapshot {
        try await run {
            async let pets: [Pet] = client.from("pets").select().order("created_at").execute().value
            async let relations: [PetRelation] = client.from("pet_relations").select().order("created_at").execute().value
            async let people: [Person] = client.from("people").select().execute().value
            async let tasks: [CareTask] = client.from("care_tasks").select().is("deleted_at", value: nil).execute().value
            async let occurrences: [TaskOccurrence] = client.from("task_occurrences").select()
                .gte("day", value: since.description).execute().value
            async let invites: [Invite] = client.rpc("my_invites").execute().value
            return try await Snapshot(pets: pets, relations: relations, people: people, tasks: tasks,
                                      occurrences: occurrences, invites: invites)
        }
    }

    /// Fires whenever a row the signed-in person can see changes in pets, their teams, routines
    /// or completions. Ends when the task reading it is cancelled.
    func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let channel = client.channel("changes-\(UUID().uuidString)")
            let stream = channel.postgresChange(AnyAction.self, schema: "public")
            let task = Task {
                do {
                    try await channel.subscribeWithError()
                } catch {
                    // The store follows again when the app next comes to the front.
                    continuation.finish()
                    return
                }
                for await _ in stream { continuation.yield() }
                continuation.finish()
            }
            continuation.onTermination = { [client] _ in
                task.cancel()
                Task { await client.removeChannel(channel) }
            }
        }
    }

    // MARK: Writes: you

    func updateProfile(name: String, photoPath: String?) async throws {
        try await call("update_profile", ["name": .string(name), "photo_path": .orNull(photoPath)])
    }

    func deleteAccount() async throws {
        try await call("delete_account", [:])
    }

    // MARK: Writes: pets

    struct NewTask {
        var kind: TaskKind
        var title: String
        var instructions: String
        var dueTime: TimeOfDay
        var timeSensitive = false
        var repeats: Repeats = .daily
        /// Weekly only: ISO day, 1 = Monday.
        var weekday: Int? = nil
        /// Once only: the day, in the pet's time zone.
        var onceOn: LocalDate? = nil

        /// The fields as the database functions take them; the schedule fields that don't apply are null.
        fileprivate var params: [String: AnyJSON] {
            ["kind": .string(kind.rawValue), "title": .string(title), "instructions": .string(instructions),
             "due_time": .string(dueTime.description), "time_sensitive": .bool(timeSensitive),
             "repeats": .string(repeats.rawValue),
             "weekday": repeats == .weekly ? weekday.map { .integer($0) } ?? .null : .null,
             "once_on": repeats == .once ? .orNull(onceOn?.description) : .null]
        }
    }

    func createPet(_ pet: Pet, routine: [NewTask]) async throws -> PetID {
        var params = Self.petFields(pet)
        params["routine"] = .array(routine.map { .object($0.params) })
        let id: UUID = try await callReturning("create_pet", params)
        return PetID(id)
    }

    func updatePet(_ pet: Pet) async throws {
        var params = Self.petFields(pet)
        params["pet_id"] = .string(pet.id.description)
        params["photo_path"] = .orNull(pet.photoPath)
        try await call("update_pet", params)
    }

    func deletePet(_ pet: PetID) async throws {
        try await call("delete_pet", ["pet_id": .string(pet.description)])
    }

    private static func petFields(_ pet: Pet) -> [String: AnyJSON] {
        [
            "name": .string(pet.name),
            "species": .string(pet.species.rawValue),
            "breed": .string(pet.breed),
            "born_on": .string(pet.bornOn.description),
            "size": .string(pet.size.rawValue),
            "time_zone": .string(pet.timeZone),
            "must_not_eat": .array(pet.mustNotEat.map { .string($0) }),
            "medical": .string(pet.medical),
            "notes": .array(pet.notes.map { .object(["title": .string($0.title), "body": .string($0.body)]) }),
            "vet_clinic": .string(pet.vetClinic),
            "vet_phone": .string(pet.vetPhone),
            "vet_address": .string(pet.vetAddress),
        ]
    }

    // MARK: Writes: care team

    func invite(to pet: PetID, phone: PhoneNumber, name: String, role: Role) async throws {
        try await call("invite", ["pet_id": .string(pet.description), "phone": .string(phone.e164),
                                  "name": .string(name), "role": .string(role.rawValue)])
    }

    func acceptInvite(to pet: PetID) async throws {
        try await call("accept_invite", ["pet_id": .string(pet.description)])
    }

    func setRole(_ role: Role, of person: PersonID, on pet: PetID) async throws {
        try await call("set_role", ["pet_id": .string(pet.description), "person_id": .string(person.description),
                                    "role": .string(role.rawValue)])
    }

    func removeMember(_ person: PersonID, from pet: PetID) async throws {
        try await call("remove_member", ["pet_id": .string(pet.description), "person_id": .string(person.description)])
    }

    // MARK: Writes: routine

    func createTask(on pet: PetID, _ task: NewTask) async throws {
        try await call("create_task", task.params.merging(["pet_id": .string(pet.description)]) { $1 })
    }

    func updateTask(_ id: TaskID, _ task: NewTask) async throws {
        try await call("update_task", task.params.merging(["task_id": .string(id.description)]) { $1 })
    }

    func deleteTask(_ id: TaskID) async throws {
        try await call("delete_task", ["task_id": .string(id.description)])
    }

    // MARK: Writes: a task on a day

    func claim(_ occurrence: OccurrenceID) async throws {
        try await call("claim", Self.occurrenceParams(occurrence))
    }

    func release(_ occurrence: OccurrenceID) async throws {
        try await call("release", Self.occurrenceParams(occurrence))
    }

    func complete(_ occurrence: OccurrenceID) async throws {
        try await call("complete", Self.occurrenceParams(occurrence))
    }

    func setNote(_ note: String, on occurrence: OccurrenceID) async throws {
        var params = Self.occurrenceParams(occurrence)
        params["note"] = .string(note)
        try await call("set_completion_note", params)
    }

    func undoCompletion(_ occurrence: OccurrenceID) async throws {
        try await call("undo_completion", Self.occurrenceParams(occurrence))
    }

    private static func occurrenceParams(_ occurrence: OccurrenceID) -> [String: AnyJSON] {
        ["task_id": .string(occurrence.taskID.description), "day": .string(occurrence.day.description)]
    }

    // MARK: Photos

    /// Stores a photo of a pet (`pets/<pet id>/…`) or of you (`people/<person id>/…`) and returns
    /// its path. The database checks the folder matches the pet or person it is saved on.
    func upload(_ jpeg: Data, folder: String, owner: UUID) async throws -> String {
        let path = "\(folder)/\(owner.uuidString.lowercased())/\(UUID().uuidString.lowercased()).jpg"
        try await run { _ = try await photos.upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg")) }
        return path
    }

    func download(_ path: String) async throws -> Data {
        try await run { try await photos.download(path: path) }
    }

    /// Deletes photos that are no longer used. Best effort: a leftover file only costs storage.
    func removePhotos(_ paths: [String]) async {
        guard !paths.isEmpty else { return }
        _ = try? await photos.remove(paths: paths)
    }

    /// Every photo in a pet's or person's folder.
    func photoPaths(folder: String, owner: UUID) async -> [String] {
        let prefix = "\(folder)/\(owner.uuidString.lowercased())"
        let files = (try? await photos.list(path: prefix)) ?? []
        return files.map { "\(prefix)/\($0.name)" }
    }

    // MARK: Calls

    private func call(_ function: String, _ params: [String: AnyJSON]) async throws {
        try await run { _ = try await client.rpc(function, params: params).execute() }
    }

    private func callReturning<T: Decodable>(_ function: String, _ params: [String: AnyJSON]) async throws -> T {
        try await run { try await client.rpc(function, params: params).execute().value }
    }

    /// Runs a request and turns whatever it throws into a `BackendError`.
    private func run<T>(_ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch let error as PostgrestError {
            throw BackendError(code: error.message)
        } catch let error as AuthError {
            throw BackendError(auth: error)
        } catch let error as URLError {
            throw BackendError(code: error.code == .cancelled ? "cancelled" : "offline")
        } catch is CancellationError {
            throw BackendError(code: "cancelled")
        } catch {
            throw BackendError(code: "unknown", detail: error.localizedDescription)
        }
    }
}

/// A pet the signed-in person has been invited to and not joined yet: enough for "Meet <pet>".
struct Invite: Decodable, Hashable, Identifiable {
    var petID: PetID
    var petName: String
    var species: Species
    var breed: String
    var photoPath: String?
    var role: Role
    var invitedBy: PersonID?
    var invitedByName: String
    var invitedAt: Date

    var id: PetID { petID }
}

/// What went wrong, as the short code the database function raised (such as `last_owner`), with
/// a sentence to show for it.
struct BackendError: LocalizedError, Equatable {
    var code: String
    var detail: String?

    init(code: String, detail: String? = nil) {
        self.code = code
        self.detail = detail
    }

    init(auth error: AuthError) {
        let text = error.localizedDescription.lowercased()
        if text.contains("expired") || text.contains("invalid") && text.contains("token") {
            self.init(code: "wrong_code")
        } else if text.contains("phone") && (text.contains("provider") || text.contains("disabled")) {
            self.init(code: "phone_sign_in_off")
        } else if text.contains("rate") || text.contains("seconds") {
            self.init(code: "too_many_codes")
        } else {
            self.init(code: "unknown", detail: error.localizedDescription)
        }
    }

    var errorDescription: String? {
        switch code {
        case "offline": "You're offline. Check your connection and try again."
        case "wrong_code": "That code didn't work. Check it, or send a new one."
        case "too_many_codes": "Too many codes sent. Wait a minute, then try again."
        case "phone_sign_in_off": "Phone sign-in isn't turned on for Bouba yet."
        case "not_signed_in": "You've been signed out. Sign in again."
        case "name_required": "Add a name first."
        case "title_required": "Every task needs a name."
        case "invalid_phone": "That doesn't look like a phone number."
        case "already_on_team": "They're already on this pet's care team."
        case "last_owner": "A pet always needs an owner. Make someone else an owner first, or delete the pet."
        case "not_an_owner": "Only owners can do that."
        case "not_a_member", "pet_not_found": "You're no longer on this pet's care team."
        case "not_on_team": "They're no longer on this pet's care team."
        case "no_invite": "That invite was withdrawn."
        case "task_not_found", "task_deleted": "That task was removed from the routine."
        case "before_task_created": "That task wasn't in the routine yet on that day."
        case "future_day": "Tasks can't be completed ahead of time."
        case "not_scheduled": "That task isn't on the routine that day."
        case "invalid_repeats", "invalid_weekday", "invalid_once_on": "Pick when the task repeats."
        case "already_completed": "Someone already completed that."
        case "already_claimed": "Someone else is already on it."
        case "not_claimed": "Nobody is on that task anymore."
        case "not_completed": "That task isn't completed anymore."
        case "not_allowed": "Only the person who did it, or an owner, can change that."
        case "invalid_time_zone", "invalid_notes", "invalid_routine", "invalid_photo_path":
            "Something about that didn't save. Try again."
        default: detail ?? "Something went wrong. Try again."
        }
    }
}

private extension AnyJSON {
    static func orNull(_ text: String?) -> AnyJSON {
        text.map { .string($0) } ?? .null
    }
}

private extension String {
    /// Auth stores numbers without the leading "+".
    var trimmingPlus: String { hasPrefix("+") ? String(dropFirst()) : self }
}
