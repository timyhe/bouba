import Foundation
import Testing
@testable import PetCareCore

@Suite("Derived values")
struct RulesTests {
    func task(_ title: String, at time: TimeOfDay, created: String, deleted: String? = nil,
              repeats: Repeats = .daily, weekday: Int? = nil, onceOn: LocalDate? = nil) -> CareTask {
        CareTask(id: TaskID(), petID: PetID(), kind: .food, title: deleted == nil ? title : "",
                 instructions: "", dueTime: time, createdAt: instant(created),
                 deletedAt: deleted.map(instant), repeats: repeats, weekday: weekday, onceOn: onceOn)
    }

    @Test func isoWeekdayStartsOnMonday() {
        #expect(date(2026, 11, 30).isoWeekday == 1)   // a Monday
        #expect(date(2026, 12, 5).isoWeekday == 6)
        #expect(date(2026, 12, 6).isoWeekday == 7)
    }

    @Test func weeklyTaskIsInTheRoutineOnItsWeekdayOnly() {
        let bath = task("Bath", at: t(10), created: "2026-11-01T12:00:00Z", repeats: .weekly, weekday: 3)
        #expect(bath.isInRoutine(on: date(2026, 12, 2), in: newYork))    // Wednesday
        #expect(!bath.isInRoutine(on: date(2026, 12, 3), in: newYork))
        #expect(bath.isInRoutine(on: date(2026, 12, 9), in: newYork))
    }

    @Test func oneTimeTaskIsInTheRoutineOnItsDayOnly() {
        let vet = task("Vet", at: t(15), created: "2026-11-01T12:00:00Z", repeats: .once, onceOn: date(2026, 12, 10))
        #expect(vet.isInRoutine(on: date(2026, 12, 10), in: newYork))
        #expect(!vet.isInRoutine(on: date(2026, 12, 9), in: newYork))
        #expect(!vet.isInRoutine(on: date(2026, 12, 11), in: newYork))
    }

    @Test func unknownScheduleShowsEveryDay() {
        let future = task("New", at: t(9), created: "2026-11-01T12:00:00Z", repeats: .unknown)
        #expect(future.isInRoutine(on: date(2026, 12, 3), in: newYork))
    }

    func pet(bornOn: LocalDate, timeZone: String = "America/New_York") -> Pet {
        Pet(id: PetID(), name: "Felix", species: .cat, breed: "", bornOn: bornOn, size: .small,
            timeZone: timeZone, photoPath: nil, mustNotEat: [], medical: "", notes: [],
            vetClinic: "", vetPhone: "", vetAddress: "", createdAt: instant("2026-01-01T00:00:00Z"))
    }

    @Test func taskIsInTheRoutineFromItsCreationDayInThePetsZone() {
        // 02:00 UTC on Dec 1 is still Nov 30 in New York.
        let feed = task("Breakfast", at: t(8), created: "2026-12-01T02:00:00Z")
        #expect(!feed.isInRoutine(on: date(2026, 11, 29), in: newYork))
        #expect(feed.isInRoutine(on: date(2026, 11, 30), in: newYork))
        #expect(!feed.isInRoutine(on: date(2026, 11, 30), in: tokyo))
        #expect(feed.isInRoutine(on: date(2026, 12, 1), in: tokyo))
    }

    @Test func deletedTaskIsNotInTheRoutine() {
        let gone = task("Walk", at: t(9), created: "2026-11-01T12:00:00Z", deleted: "2026-11-20T12:00:00Z")
        #expect(gone.isDeleted)
        #expect(!gone.isInRoutine(on: date(2026, 11, 30), in: newYork))
    }

    @Test func dueIsTheDueTimeOnThatDayInTheZone() {
        let feed = task("Breakfast", at: t(8), created: "2026-01-01T12:00:00Z")
        #expect(feed.due(on: date(2026, 3, 8), in: newYork) == instant("2026-03-08T08:00:00-04:00"))
    }

    @Test func routineIsOrderedByDueTimeThenCreation() {
        let dinner = task("Dinner", at: t(18), created: "2026-11-01T12:00:00Z")
        let walk = task("Walk", at: t(8), created: "2026-11-02T12:00:00Z")
        let breakfast = task("Breakfast", at: t(8), created: "2026-11-01T12:00:00Z")
        let later = task("Meds", at: t(7), created: "2026-12-05T12:00:00Z")
        let gone = task("Old", at: t(6), created: "2026-11-01T12:00:00Z", deleted: "2026-11-02T12:00:00Z")
        let routine = [dinner, walk, gone, later, breakfast].routine(on: date(2026, 11, 30), in: newYork)
        #expect(routine.map(\.title) == ["Breakfast", "Walk", "Dinner"])
    }

    @Test func ageIsWholeYearsSinceBornOn() {
        let felix = pet(bornOn: date(2018, 3, 1))
        #expect(felix.age(on: instant("2026-02-28T12:00:00-05:00")) == 7)
        #expect(felix.age(on: instant("2026-03-01T12:00:00-05:00")) == 8)
        // 03:00 UTC on Mar 1 is still Feb 28 in New York.
        #expect(felix.age(on: instant("2026-03-01T03:00:00Z")) == 7)
        #expect(pet(bornOn: date(2026, 12, 1)).age(on: instant("2026-11-30T12:00:00Z")) == 0)
    }

    @Test func unrecognizedTimeZoneIsUTC() throws {
        let lost = pet(bornOn: date(2018, 3, 1), timeZone: "Mars/Olympus_Mons")
        #expect(lost.zone == .gmt)
        #expect(pet(bornOn: date(2018, 3, 1)).zone == newYork)
    }

    @Test func joinedAndDeletedFollowTheirTimestamps() {
        var relation = PetRelation(petID: PetID(), personID: PersonID(), role: .sitter,
                                   invitedBy: PersonID(), joinedAt: nil, createdAt: .now)
        #expect(!relation.isJoined)
        relation.joinedAt = .now
        #expect(relation.isJoined)

        var person = Person(id: PersonID(), phone: PhoneNumber("917-555-0101"), name: "Andrew",
                            photoPath: nil, createdAt: .now, deletedAt: nil)
        #expect(!person.isDeleted)
        person.deletedAt = .now
        #expect(person.isDeleted)
    }
}
