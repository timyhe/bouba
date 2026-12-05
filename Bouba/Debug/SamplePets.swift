#if DEBUG
import Foundation
import PetCareCore

/// Felix and Mochi, the sample pets from before the backend. Added from the debug panel to the
/// signed-in account: the pets, their details and routines are real and saved to Supabase like any
/// pet you create. What the backend has nowhere to store yet (amounts, vet permission, contacts,
/// Getting in) goes in the mock stores, so it shows when those hidden features are on, until relaunch.
/// So do a few days of past completions by a sample sitter, Maya, and some updates she posted: the
/// backend can't record either (completions are always yours, today), so they're mock too.
extension AppStore {
    private struct SampleTask {
        var kind: TaskKind
        var title: String
        var hour: Int
        var minute: Int
        var amount = ""
        var instructions = ""
        var isTimeSensitive = false
    }

    private struct SampleUpdate {
        var hoursAgo: Double
        var text: String
        var mood: String?
    }

    /// A note or quick answer on one past completion.
    private struct SampleCompletion {
        var daysAgo: Int
        var title: String
        var note = ""
        var option: String?
        /// Done by you instead of Maya.
        var byMe = false
    }

    private struct SamplePet {
        var pet: Pet
        var tasks: [SampleTask]
        var color: Int
        var vetPermission: VetPermission
        var contacts: [MockContact]
        var home: HomeAccess?
        var updates: [SampleUpdate] = []
        /// Notes and answers on particular past completions; every other routine task is done by Maya.
        var history: [SampleCompletion] = []
        /// Past completions to leave out, as (days ago, task title), so the history isn't too perfect.
        var missed: [(Int, String)] = []
    }

    /// Whether both sample pets are on your account. Matched by name and breed, so your own pet
    /// called Felix doesn't count as the sample one.
    var hasSamplePets: Bool {
        [Self.felix, Self.mochi].allSatisfy(hasSample)
    }

    private func hasSample(_ sample: SamplePet) -> Bool {
        pets.contains { $0.name == sample.pet.name && $0.breed == sample.pet.breed }
    }

    /// The sample pet already on your account, if any.
    private func existing(_ sample: SamplePet) -> PetID? {
        pets.first { $0.name == sample.pet.name && $0.breed == sample.pet.breed }?.id
    }

    /// Adds Felix and Mochi to your account, skipping one that's already there, then fills in their mock
    /// data. Mock data is lost on relaunch, so this also refills it for sample pets added before.
    func addSamplePets() async throws {
        if mockSharedHome.isEmpty {
            mockSharedHome = HomeAccess(address: "27-14 Jackson Ave, Apt 5C\nLong Island City, NY",
                                        entry: "Lockbox on the front gate",
                                        code: "4821",
                                        wifiName: "FelixFanClub",
                                        wifiPassword: "goodboy2024")
        }
        for sample in [Self.felix, Self.mochi] {
            let id: PetID
            if let found = existing(sample) {
                id = found
            } else {
                id = try await createPet(sample.pet, routine: sample.tasks.map {
                    Backend.NewTask(kind: $0.kind, title: $0.title, instructions: $0.instructions,
                                    dueTime: TimeOfDay(hour: $0.hour, minute: $0.minute),
                                    timeSensitive: $0.isTimeSensitive)
                }, photo: nil)
            }
            // MOCK DATA: the parts the backend can't store yet.
            MockPetColors.picked[id] = sample.color
            mockVetPermissions[id] = sample.vetPermission
            mockContacts[id] = sample.contacts
            if let home = sample.home { mockPetHomes[id] = home }
            addSampleHistory(sample, to: id)
            for task in tasks where task.petID == id {
                guard let match = sample.tasks.first(where: { $0.title == task.title }),
                      !match.amount.isEmpty else { continue }
                mockTaskAmounts[task.id] = match.amount
            }
        }
    }

    /// The sample sitter, credited with the past completions and updates. Not on the backend.
    private static let sitter = Person(id: PersonID(), phone: PhoneNumber("(917) 555-0123"), name: "Maya",
                                       photoPath: nil, createdAt: Date(), deletedAt: nil)

    /// How many days back the sample history goes.
    private static let historyDays = 5

    /// MOCK DATA: the last few days of the pet's routine done, mostly by Maya, and the updates she posted.
    private func addSampleHistory(_ sample: SamplePet, to id: PetID) {
        guard let pet = pets.first(where: { $0.id == id }) else { return }
        let sitter = Self.sitter
        mockPeople[sitter.id] = sitter
        let today = pet.today
        let routine = tasks.filter { $0.petID == id }
        // Replace what an earlier tap added, so tapping again doesn't double it.
        let taskIDs = Set(routine.map(\.id))
        for key in mockPastCompletions.keys where taskIDs.contains(key.taskID) {
            mockPastCompletions[key] = nil
            mockCompletionDetails[key] = nil
        }
        mockUpdates.removeAll { $0.petID == id && $0.personID == sitter.id }
        for daysAgo in 1...Self.historyDays {
            let day = today.adding(days: -daysAgo)
            for (index, task) in routine.enumerated()
            where !sample.missed.contains(where: { $0.0 == daysAgo && $0.1 == task.title }) {
                let extra = sample.history.first { $0.daysAgo == daysAgo && $0.title == task.title }
                let by = extra?.byMe == true ? (me?.id ?? sitter.id) : sitter.id
                // A few minutes either side of due, varied by day and task.
                let offset = (daysAgo * 7 + index * 5) % 19 - 6
                let occurrence = TaskOccurrence(taskID: task.id, day: day, claimedBy: nil, claimedAt: nil,
                                                completedBy: by, completedAt: task.due(on: day, in: pet.zone).adding(minutes: offset),
                                                note: extra?.note ?? "")
                mockPastCompletions[occurrence.id] = occurrence
                if let option = extra?.option {
                    mockCompletionDetails[occurrence.id] = MockCompletionDetail(option: option, photo: nil)
                }
            }
        }
        for update in sample.updates {
            mockUpdates.append(MockPetUpdate(petID: id, date: Date().addingTimeInterval(-update.hoursAgo * 3600),
                                             by: sitter.name, personID: sitter.id, text: update.text, mood: update.mood))
        }
        // So the newest of it shows as unread.
        mockNotificationsSeenAt = min(mockNotificationsSeenAt, Date().addingTimeInterval(-16 * 3600))
    }

    private static func samplePet(name: String, species: Species, breed: String, age: Int, size: PetSize,
                                  notes: [PetNote], mustNotEat: [String], medical: String,
                                  vetClinic: String, vetPhone: String, vetAddress: String) -> Pet {
        Pet(id: PetID(), name: name, species: species, breed: breed, bornOn: Pet.bornOn(yearsAgo: age),
            size: size, timeZone: TimeZone.current.identifier, photoPath: nil, mustNotEat: mustNotEat,
            medical: medical, notes: notes, vetClinic: vetClinic, vetPhone: vetPhone,
            vetAddress: vetAddress, createdAt: Date())
    }

    private static var felix: SamplePet {
        SamplePet(
            pet: samplePet(
                name: "Felix", species: .dog, breed: "Goldendoodle", age: 8, size: .medium,
                notes: [
                    PetNote(title: "Personality", body: "Easy-going and loves everyone. A little shy around big dogs at first."),
                    PetNote(title: "Bedtime", body: "Sleeps in his bed in the living room. Lights out around 10 PM."),
                    PetNote(title: "Leash & walks", body: "Harness on the hook by the door. Keep him leashed except in the dog run."),
                ],
                mustNotEat: ["Chocolate", "Grapes & raisins", "Cooked bones", "Onions & garlic"],
                medical: "Mild arthritis in his back legs — joint supplement every morning. No allergies.",
                vetClinic: "LIC Animal Hospital", vetPhone: "(718) 555-0142",
                vetAddress: "10-40 Jackson Ave, Long Island City"),
            tasks: [
                SampleTask(kind: .bathroom, title: "Morning potty", hour: 8, minute: 0,
                           instructions: "Quick trip out front. He likes the tree by the hydrant."),
                SampleTask(kind: .medication, title: "Joint supplement", hour: 8, minute: 15, amount: "1 chew",
                           instructions: "Give with breakfast. He'll take it right from your hand — chews are in the jar next to the coffee maker.",
                           isTimeSensitive: true),
                SampleTask(kind: .food, title: "Breakfast", hour: 8, minute: 15, amount: "1 cup kibble",
                           instructions: "Kibble is in the bin under the sink, scoop inside. Once a day only — he will beg. Stay strong!",
                           isTimeSensitive: true),
                SampleTask(kind: .walk, title: "Walk", hour: 12, minute: 0, amount: "30 min",
                           instructions: "Harness + leash are on the hook by the door. Pulls a little at first, then settles. Friendly with people, a bit shy with big dogs."),
                SampleTask(kind: .play, title: "Park & social time", hour: 15, minute: 30, amount: "30 min",
                           instructions: "The dog run at Gantry Plaza is his favorite. Recall is good — say \"Felix, come!\" and show a treat."),
                SampleTask(kind: .bathroom, title: "Afternoon potty", hour: 17, minute: 0),
                SampleTask(kind: .treat, title: "Treats", hour: 18, minute: 0, amount: "1–2 biscuits",
                           instructions: "A couple of treats a day are fine. Biscuits are in the top kitchen drawer."),
                SampleTask(kind: .water, title: "Last water", hour: 19, minute: 45, amount: "Fill bowl",
                           instructions: "Top up his bowl, then pick it up at 8 PM. No water after 8 so he sleeps through the night.",
                           isTimeSensitive: true),
                SampleTask(kind: .bathroom, title: "Bedtime potty", hour: 20, minute: 0),
            ],
            color: 0,
            vetPermission: .anytime,
            contacts: [MockContact(name: "Luis", relation: "Doorman", phone: "(917) 555-0188")],
            home: HomeAccess(notes: "Spare key with the doorman — ask for Luis."),
            updates: [
                SampleUpdate(hoursAgo: 3, text: "Gantry dog run was packed today. He made two new friends!", mood: "Playful"),
                SampleUpdate(hoursAgo: 27, text: "Out cold on the couch after the walk.", mood: "Sleepy"),
                SampleUpdate(hoursAgo: 74, text: "", mood: "Missing you"),
            ],
            history: [
                SampleCompletion(daysAgo: 1, title: "Breakfast", note: "Inhaled it as usual.", option: "Ate it all"),
                SampleCompletion(daysAgo: 1, title: "Walk", note: "Long loop along the river, he loved it.", option: "45 min"),
                SampleCompletion(daysAgo: 1, title: "Bedtime potty", byMe: true),
                SampleCompletion(daysAgo: 2, title: "Joint supplement", option: "Given"),
                SampleCompletion(daysAgo: 2, title: "Breakfast", note: "Left a little, finished it by lunch.", option: "Ate some"),
                SampleCompletion(daysAgo: 2, title: "Park & social time", note: "A bit stiff on the stairs after, nothing major."),
                SampleCompletion(daysAgo: 3, title: "Morning potty", option: "Both"),
                SampleCompletion(daysAgo: 3, title: "Treats", byMe: true),
                SampleCompletion(daysAgo: 4, title: "Walk", note: "Rain, so a short one.", option: "15 min"),
                SampleCompletion(daysAgo: 5, title: "Joint supplement", note: "Spat it out once, took it the second time.", option: "Hidden in food"),
            ],
            missed: [(3, "Afternoon potty"), (4, "Park & social time"), (5, "Treats")])
    }

    private static var mochi: SamplePet {
        SamplePet(
            pet: samplePet(
                name: "Mochi", species: .cat, breed: "Tabby", age: 4, size: .small,
                notes: [PetNote(title: "Feeding", body: "Automatic feeder dispenses at 7 AM and 6 PM. Just make sure it isn't jammed.")],
                mustNotEat: ["Lilies (toxic!)", "Milk"], medical: "",
                vetClinic: "LIC Animal Hospital", vetPhone: "(718) 555-0142", vetAddress: ""),
            tasks: [
                SampleTask(kind: .litter, title: "Scoop litter", hour: 9, minute: 0,
                           instructions: "Litter box is in the bathroom. Bags and scoop are on the shelf above.",
                           isTimeSensitive: true),
                SampleTask(kind: .water, title: "Clean water bowl", hour: 9, minute: 0, amount: "Rinse & refill",
                           instructions: "Rinse the fountain bowl and refill with filtered water from the fridge."),
                SampleTask(kind: .play, title: "Play time", hour: 19, minute: 0, amount: "15 min",
                           instructions: "She loves the feather wand (in the basket by the couch). The automatic feeder handles meals."),
            ],
            color: 4,
            vetPermission: .callFirst,
            contacts: [],
            home: nil,
            updates: [
                SampleUpdate(hoursAgo: 20, text: "Caught her sleeping in the laundry basket again.", mood: "Sleepy"),
                SampleUpdate(hoursAgo: 50, text: "Feeder was jammed this morning, cleared it and she ate.", mood: "Ate well"),
            ],
            history: [
                SampleCompletion(daysAgo: 1, title: "Play time", note: "Went wild for the feather wand.", option: "20 min"),
                SampleCompletion(daysAgo: 2, title: "Clean water bowl", option: "Cleaned bowl"),
                SampleCompletion(daysAgo: 3, title: "Scoop litter", byMe: true),
                SampleCompletion(daysAgo: 4, title: "Play time", note: "Not in the mood, mostly watched the birds."),
            ],
            missed: [(2, "Play time")])
    }
}
#endif
