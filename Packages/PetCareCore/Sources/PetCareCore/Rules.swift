import Foundation

// Values derived from the stored columns instead of being stored themselves.

extension Person {
    public var isDeleted: Bool { deletedAt != nil }
}

extension PetRelation {
    /// False while the relation is still an invite.
    public var isJoined: Bool { joinedAt != nil }
}

extension Pet {
    /// The zone every "day" for this pet is in. UTC when `timeZone` is not a recognized IANA id.
    public var zone: TimeZone { TimeZone(identifier: timeZone) ?? .gmt }

    /// Whole years since `bornOn`, as of `date` in the pet's zone.
    public func age(on date: Date) -> Int {
        let today = LocalDate(date, in: zone)
        let hadBirthday = (today.month, today.day) >= (bornOn.month, bornOn.day)
        return max(today.year - bornOn.year - (hadBirthday ? 0 : 1), 0)
    }
}

extension CareTask {
    public var isDeleted: Bool { deletedAt != nil }

    /// A task is in the routine on `day` when it is not deleted, was created on or before that
    /// day in the pet's zone, and its schedule falls on that day.
    public func isInRoutine(on day: LocalDate, in zone: TimeZone) -> Bool {
        !isDeleted && LocalDate(createdAt, in: zone) <= day && isScheduled(on: day)
    }

    /// Whether the task's schedule alone falls on `day`. A schedule from a newer build counts as
    /// every day, so its task still shows.
    public func isScheduled(on day: LocalDate) -> Bool {
        switch repeats {
        case .daily, .unknown: true
        case .weekly: day.isoWeekday == weekday
        case .once: day == onceOn
        }
    }

    /// The instant the task is due on `day` in the pet's zone.
    public func due(on day: LocalDate, in zone: TimeZone) -> Date {
        dueTime.on(day, in: zone)
    }
}

extension Sequence<CareTask> {
    /// The tasks in the routine on `day`, ordered by due time, then by creation.
    public func routine(on day: LocalDate, in zone: TimeZone) -> [CareTask] {
        filter { $0.isInRoutine(on: day, in: zone) }
            .sorted { ($0.dueTime, $0.createdAt) < ($1.dueTime, $1.createdAt) }
    }
}
