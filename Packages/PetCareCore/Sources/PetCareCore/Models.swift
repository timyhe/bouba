import Foundation

// Each struct mirrors one table in supabase/migrations/0001_data_model.sql: one property per
// column, named in camelCase. Read and write them with `JSONDecoder.database` and
// `JSONEncoder.database`.

public struct Person: Codable, Hashable, Sendable, Identifiable {
    public var id: PersonID
    public var phone: PhoneNumber?   // nil only when deleted
    public var name: String
    public var photoPath: String?
    public var createdAt: Date
    public var deletedAt: Date?

    public init(id: PersonID, phone: PhoneNumber?, name: String, photoPath: String?,
                createdAt: Date, deletedAt: Date?) {
        self.id = id
        self.phone = phone
        self.name = name
        self.photoPath = photoPath
        self.createdAt = createdAt
        self.deletedAt = deletedAt
    }
}

public struct Pet: Codable, Hashable, Sendable, Identifiable {
    public var id: PetID
    public var name: String
    public var species: Species
    public var breed: String
    public var bornOn: LocalDate     // first of the birth month
    public var size: PetSize
    public var timeZone: String      // IANA id
    public var photoPath: String?
    public var mustNotEat: [String]
    public var medical: String
    public var notes: [PetNote]      // in display order
    public var vetClinic: String
    public var vetPhone: String
    public var vetAddress: String
    public var createdAt: Date

    public init(id: PetID, name: String, species: Species, breed: String, bornOn: LocalDate,
                size: PetSize, timeZone: String, photoPath: String?, mustNotEat: [String],
                medical: String, notes: [PetNote], vetClinic: String, vetPhone: String,
                vetAddress: String, createdAt: Date) {
        self.id = id
        self.name = name
        self.species = species
        self.breed = breed
        self.bornOn = bornOn
        self.size = size
        self.timeZone = timeZone
        self.photoPath = photoPath
        self.mustNotEat = mustNotEat
        self.medical = medical
        self.notes = notes
        self.vetClinic = vetClinic
        self.vetPhone = vetPhone
        self.vetAddress = vetAddress
        self.createdAt = createdAt
    }
}

public struct PetNote: Codable, Hashable, Sendable {
    public var title: String
    public var body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

public struct PetRelation: Codable, Hashable, Sendable {
    public var petID: PetID
    public var personID: PersonID
    public var role: Role
    public var invitedBy: PersonID?  // nil for the person who created the pet
    public var joinedAt: Date?       // nil = invited, not joined yet
    public var createdAt: Date

    public init(petID: PetID, personID: PersonID, role: Role, invitedBy: PersonID?,
                joinedAt: Date?, createdAt: Date) {
        self.petID = petID
        self.personID = personID
        self.role = role
        self.invitedBy = invitedBy
        self.joinedAt = joinedAt
        self.createdAt = createdAt
    }
}

public struct CareTask: Codable, Hashable, Sendable, Identifiable {
    public var id: TaskID
    public var petID: PetID
    public var kind: TaskKind
    public var title: String
    public var instructions: String
    public var dueTime: TimeOfDay    // on each day it happens, in the pet's time zone
    public var createdAt: Date
    public var deletedAt: Date?
    public var timeSensitive: Bool   // has to happen at its due time
    public var repeats: Repeats
    public var weekday: Int?         // weekly: ISO day, 1 = Monday
    public var onceOn: LocalDate?    // once: the day, in the pet's time zone

    public init(id: TaskID, petID: PetID, kind: TaskKind, title: String, instructions: String,
                dueTime: TimeOfDay, createdAt: Date, deletedAt: Date?, timeSensitive: Bool = false,
                repeats: Repeats = .daily, weekday: Int? = nil, onceOn: LocalDate? = nil) {
        self.id = id
        self.petID = petID
        self.kind = kind
        self.title = title
        self.instructions = instructions
        self.dueTime = dueTime
        self.createdAt = createdAt
        self.deletedAt = deletedAt
        self.timeSensitive = timeSensitive
        self.repeats = repeats
        self.weekday = weekday
        self.onceOn = onceOn
    }
}

public struct TaskOccurrence: Codable, Hashable, Sendable, Identifiable {
    public var taskID: TaskID
    public var day: LocalDate        // a day in the pet's time zone
    public var claimedBy: PersonID?
    public var claimedAt: Date?
    public var completedBy: PersonID?
    public var completedAt: Date?
    public var note: String

    public init(taskID: TaskID, day: LocalDate, claimedBy: PersonID?, claimedAt: Date?,
                completedBy: PersonID?, completedAt: Date?, note: String) {
        self.taskID = taskID
        self.day = day
        self.claimedBy = claimedBy
        self.claimedAt = claimedAt
        self.completedBy = completedBy
        self.completedAt = completedAt
        self.note = note
    }
}

// MARK: - Enums

/// An enum stored as text. Raw values are the database strings. A string this build does not
/// recognize decodes as `.unknown`, so a row written by a newer build still loads. `.unknown`
/// is never in the database and encoding it throws, so it can never overwrite a newer value.
public protocol DatabaseEnum: RawRepresentable<String>, Codable, Hashable, Sendable {
    static var unknown: Self { get }
}

extension DatabaseEnum {
    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: text) ?? .unknown
    }

    public func encode(to encoder: Encoder) throws {
        guard self != .unknown else {
            throw EncodingError.invalidValue(self, .init(codingPath: encoder.codingPath,
                                                         debugDescription: "\(Self.self).unknown cannot be stored"))
        }
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum Species: String, DatabaseEnum, CaseIterable {
    case unknown, dog, cat, other
}

public enum PetSize: String, DatabaseEnum, CaseIterable {
    case unknown, small, medium, large
    case extraLarge = "extra_large"
}

public enum Role: String, DatabaseEnum, CaseIterable {
    case unknown, owner, sitter
}

public enum TaskKind: String, DatabaseEnum, CaseIterable {
    case unknown, food, water, medication, bathroom, walk, play, litter, treat, grooming, custom
}

/// How often a task happens: every day, one day a week (`weekday`), or once (`onceOn`).
public enum Repeats: String, DatabaseEnum, CaseIterable {
    case unknown, daily, weekly, once
}

// MARK: - JSON

extension JSONDecoder {
    /// Decodes rows as Postgres and PostgREST send them: snake_case keys, `timestamptz` with
    /// fractional seconds and a UTC offset.
    public static let database: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .custom { path in DatabaseKey(column: path.last!.stringValue) }
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = Timestamp.date(from: text) else {
                throw DecodingError.dataCorruptedError(in: container,
                                                       debugDescription: "Expected a timestamptz, got \(text)")
            }
            return date
        }
        return decoder
    }()
}

extension JSONEncoder {
    /// Encodes rows for Postgres: snake_case keys and `timestamptz` to the microsecond.
    public static let database: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Timestamp.string(from: date))
        }
        return encoder
    }()
}

/// Maps a column name to its property name. Foundation's `.convertFromSnakeCase` turns `pet_id`
/// into `petId`; Swift style is `petID`, so an `id` word is uppercased.
private struct DatabaseKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(column: String) {
        let words = column.split(separator: "_")
        stringValue = words.enumerated().map { index, word in
            if index == 0 { return String(word) }
            return word == "id" ? "ID" : word.prefix(1).uppercased() + word.dropFirst()
        }.joined()
    }

    init?(stringValue: String) { self.init(column: stringValue) }
    init?(intValue: Int) { nil }
}

/// `timestamptz` text such as "2026-11-30T17:03:12.345678+00:00". Foundation's `.iso8601`
/// strategy rejects fractional seconds, and its fractional format style keeps only milliseconds.
private enum Timestamp {
    static func date(from text: String) -> Date? {
        var whole = text
        var fraction = 0.0
        if let dot = text.firstIndex(of: "."), let timeStart = text.firstIndex(of: "T"), dot > timeStart {
            let digits = text[text.index(after: dot)...].prefix(while: \.isNumber)
            guard !digits.isEmpty, let value = Double("0." + digits) else { return nil }
            fraction = value
            whole.removeSubrange(dot..<digits.endIndex)
        }
        guard let date = try? Date(whole, strategy: .iso8601) else { return nil }
        return date.addingTimeInterval(fraction)
    }

    static func string(from date: Date) -> String {
        var seconds = date.timeIntervalSince1970.rounded(.down)
        var micros = Int(((date.timeIntervalSince1970 - seconds) * 1_000_000).rounded())
        if micros == 1_000_000 {
            seconds += 1
            micros = 0
        }
        let whole = Date(timeIntervalSince1970: seconds).formatted(.iso8601)   // "2026-11-30T17:03:12Z"
        return whole.dropLast() + String(format: ".%06d", micros) + "+00:00"
    }
}
