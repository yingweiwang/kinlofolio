import SwiftUI
import KinlofolioCatalog

private struct EntityDate: Codable {
    var value: Date?
    var accurate = true
}

private struct PersonRecord: Codable, Identifiable {
    enum Status: String, Codable, CaseIterable { case live = "Live", passedAway = "Passed away" }
    enum Gender: String, CaseIterable { case male = "Male", female = "Female" }

    var id = UUID()
    var name = ""
    var otherName = ""
    var status: Status = .live
    var gender = ""
    var birth = EntityDate()
    var death = EntityDate()
    var bio = ""
    var alias = ""
}

private struct FamilyRecord: Codable, Identifiable {
    enum Status: String, Codable, CaseIterable { case exists = "Exists", noLongerExists = "No longer exists" }

    var id = UUID()
    var name = ""
    var otherName = ""
    var status: Status = .exists
    var creation = EntityDate()
    var disappearance = EntityDate()
    var headID: UUID?
    var note = ""
    var alias = ""

    private enum CodingKeys: String, CodingKey {
        case id, name, otherName, status, creation, disappearance, headID, alias, note, history
    }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        otherName = try values.decode(String.self, forKey: .otherName)
        status = try values.decode(Status.self, forKey: .status)
        creation = try values.decode(EntityDate.self, forKey: .creation)
        disappearance = try values.decode(EntityDate.self, forKey: .disappearance)
        headID = try values.decodeIfPresent(UUID.self, forKey: .headID)
        alias = try values.decode(String.self, forKey: .alias)
        note = try values.decodeIfPresent(String.self, forKey: .note)
            ?? values.decodeIfPresent(String.self, forKey: .history) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(otherName, forKey: .otherName)
        try values.encode(status, forKey: .status)
        try values.encode(creation, forKey: .creation)
        try values.encode(disappearance, forKey: .disappearance)
        try values.encodeIfPresent(headID, forKey: .headID)
        try values.encode(alias, forKey: .alias)
        try values.encode(note, forKey: .note)
        // Earlier builds still require this key when loading the entire entity store.
        try values.encode(note, forKey: .history)
    }
}

private struct HouseRecord: Codable, Identifiable {
    enum HoldingType: String, Codable, CaseIterable { case own = "Own", rent = "Rent" }
    enum Status: String, Codable, CaseIterable { case holding = "Holding", noLongerHolding = "No longer holding" }

    var id = UUID()
    var name = ""
    var address = ""
    var otherName = ""
    var otherAddress = ""
    var size: Double?
    var holdingType: HoldingType = .own
    var moveIn = EntityDate()
    var status: Status = .holding
    var moveOut = EntityDate()
    var tagIDs: Set<UUID>?
    var note = ""

    private enum CodingKeys: String, CodingKey {
        case id, name, address, otherName, otherAddress, size, holdingType, moveIn, status, moveOut, tagIDs, note
    }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        address = try values.decode(String.self, forKey: .address)
        otherName = try values.decode(String.self, forKey: .otherName)
        otherAddress = try values.decode(String.self, forKey: .otherAddress)
        size = try values.decodeIfPresent(Double.self, forKey: .size)
        holdingType = try values.decode(HoldingType.self, forKey: .holdingType)
        moveIn = try values.decode(EntityDate.self, forKey: .moveIn)
        status = try values.decode(Status.self, forKey: .status)
        moveOut = try values.decode(EntityDate.self, forKey: .moveOut)
        tagIDs = try values.decodeIfPresent(Set<UUID>.self, forKey: .tagIDs)
        note = try values.decodeIfPresent(String.self, forKey: .note) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(address, forKey: .address)
        try values.encode(otherName, forKey: .otherName)
        try values.encode(otherAddress, forKey: .otherAddress)
        try values.encodeIfPresent(size, forKey: .size)
        try values.encode(holdingType, forKey: .holdingType)
        try values.encode(moveIn, forKey: .moveIn)
        try values.encode(status, forKey: .status)
        try values.encode(moveOut, forKey: .moveOut)
        try values.encodeIfPresent(tagIDs, forKey: .tagIDs)
        try values.encode(note, forKey: .note)
    }
}

private struct FamilyMembership: Codable, Hashable {
    let personID: UUID
    let familyID: UUID
}

private struct EventRecord: Codable, Identifiable {
    var id = UUID()
    var date = EntityDate()
    var description = ""
    var alias = ""

    var note: String?

}

private struct EventFamily: Codable, Hashable {
    let eventID: UUID
    let familyID: UUID
}

private struct EventPerson: Codable, Hashable {
    let eventID: UUID
    let personID: UUID
}

private struct EntityRecords: Codable {
    var people: [PersonRecord] = []
    var families: [FamilyRecord] = []
    var houses: [HouseRecord] = []
    var memberships: Set<FamilyMembership> = []
    var events: [EventRecord] = []
    var eventFamilies: Set<EventFamily> = []
    var eventPeople: Set<EventPerson> = []

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        people = try values.decode([PersonRecord].self, forKey: .people)
        families = try values.decode([FamilyRecord].self, forKey: .families)
        houses = try values.decodeIfPresent([HouseRecord].self, forKey: .houses) ?? []
        memberships = try values.decode(Set<FamilyMembership>.self, forKey: .memberships)
        events = try values.decodeIfPresent([EventRecord].self, forKey: .events) ?? []
        eventFamilies = try values.decodeIfPresent(Set<EventFamily>.self, forKey: .eventFamilies) ?? []
        eventPeople = try values.decodeIfPresent(Set<EventPerson>.self, forKey: .eventPeople) ?? []
    }
}

@MainActor
final class EntityStore: ObservableObject {
    @Published fileprivate private(set) var records = EntityRecords()
    @Published private(set) var loadError: String?
    private static let defaultAudienceKey = "library.defaultAudienceFamilyID"
    @Published var defaultAudienceFamilyID: UUID? {
        didSet {
            UserDefaults.standard.set(defaultAudienceFamilyID?.uuidString, forKey: Self.defaultAudienceKey)
        }
    }

    var audienceFamilies: [EntityLibraryTag] {
        libraryTags.filter { $0.category == .family }
    }

    var defaultAudience: EntityLibraryTag? {
        libraryTags.first { $0.category == .family && $0.id == defaultAudienceFamilyID }
    }

    private var file: URL?

    init() {
        defaultAudienceFamilyID = UserDefaults.standard.string(forKey: Self.defaultAudienceKey).flatMap(UUID.init(uuidString:))
        do {
            let support = try FileManager.default.url(for: .applicationSupportDirectory,
                                                      in: .userDomainMask, appropriateFor: nil, create: true)
            let url = support.appendingPathComponent("Kinlofolio/Entities.json")
            file = url
            try reloadFromDisk()
        } catch {
            loadError = error.localizedDescription
        }
    }

    static func validateBackup(in directory: URL) throws {
        _ = try readRecords(in: directory)
    }

    func reloadFromDisk() throws {
        guard let file else { throw CocoaError(.fileReadUnknown) }
        records = try Self.readRecords(in: file.deletingLastPathComponent())
        loadError = nil
    }

    private static func readRecords(in directory: URL) throws -> EntityRecords {
        let file = directory.appendingPathComponent("Entities.json")
        do {
            return try JSONDecoder().decode(EntityRecords.self, from: Data(contentsOf: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return EntityRecords()
        }
    }

    fileprivate func save(_ person: PersonRecord) throws {
        try update { records in
            if let index = records.people.firstIndex(where: { $0.id == person.id }) {
                records.people[index] = person
            } else {
                records.people.append(person)
            }
        }
    }

    fileprivate func save(_ family: FamilyRecord, people: Set<UUID>) throws {
        try update { records in
            var family = family
            if let head = family.headID, !records.people.contains(where: { $0.id == head }) {
                family.headID = nil
            }
            var memberIDs = people
            if let head = family.headID { memberIDs.insert(head) }
            if let index = records.families.firstIndex(where: { $0.id == family.id }) {
                records.families[index] = family
            } else {
                records.families.append(family)
            }
            records.memberships = records.memberships.filter { $0.familyID != family.id }
            for person in records.people where memberIDs.contains(person.id) {
                records.memberships.insert(.init(personID: person.id, familyID: family.id))
            }
        }
    }

    func add(person: UUID, to family: UUID) throws {
        guard records.people.contains(where: { $0.id == person }),
              records.families.contains(where: { $0.id == family }) else { return }
        try update { $0.memberships.insert(.init(personID: person, familyID: family)) }
    }

    fileprivate func save(_ event: EventRecord, familyIDs: Set<UUID>, personIDs: Set<UUID>) throws {
        try update { records in
            if let index = records.events.firstIndex(where: { $0.id == event.id }) {
                records.events[index] = event
            } else {
                records.events.append(event)
            }
            records.eventFamilies = records.eventFamilies.filter { $0.eventID != event.id }
            for family in records.families where familyIDs.contains(family.id) {
                records.eventFamilies.insert(.init(eventID: event.id, familyID: family.id))
            }
            records.eventPeople = records.eventPeople.filter { $0.eventID != event.id }
            for person in records.people where personIDs.contains(person.id) {
                records.eventPeople.insert(.init(eventID: event.id, personID: person.id))
            }
        }
    }

    func deleteEvent(_ id: UUID) throws {
        try update { records in
            records.events.removeAll { $0.id == id }
            records.eventPeople = records.eventPeople.filter { $0.eventID != id }
            records.eventFamilies = records.eventFamilies.filter { $0.eventID != id }
        }
    }

    func deletePerson(_ id: UUID) throws {
        try update { records in
            records.people.removeAll { $0.id == id }
            for index in records.houses.indices { records.houses[index].tagIDs?.remove(id) }
            records.eventPeople = records.eventPeople.filter { $0.personID != id }
            for index in records.families.indices where records.families[index].headID == id {
                records.families[index].headID = nil
            }
            records.memberships = records.memberships.filter { $0.personID != id }
        }
    }

    func deleteFamily(_ id: UUID) throws {
        try update { records in
            records.families.removeAll { $0.id == id }
            for index in records.houses.indices { records.houses[index].tagIDs?.remove(id) }
            records.eventFamilies = records.eventFamilies.filter { $0.familyID != id }
            records.memberships = records.memberships.filter { $0.familyID != id }
        }
        if defaultAudienceFamilyID == id { defaultAudienceFamilyID = nil }
    }

    fileprivate func save(_ house: HouseRecord) throws {
        try update { records in
            if let index = records.houses.firstIndex(where: { $0.id == house.id }) {
                records.houses[index] = house
            } else {
                records.houses.append(house)
            }
        }
    }

    var libraryTags: [EntityLibraryTag] {
        let families = sortedFamilies.map {
            EntityLibraryTag(id: $0.id, category: .family, alias: $0.alias, fallback: $0.name)
        }
        let people = sortedPeople.map {
            EntityLibraryTag(id: $0.id, category: .person, alias: $0.alias, fallback: $0.name)
        }
        let events = sortedEvents.map {
            EntityLibraryTag(id: $0.id, category: .event, alias: $0.alias, fallback: $0.description)
        }
        let houses = sortedHouses.map {
            EntityLibraryTag(id: $0.id, category: .house, alias: "", fallback: $0.name)
        }
        return families + people + events + houses
    }

    func matchingLibraryTagIDs(_ search: String, in group: PreviewGroup) -> [UUID] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        return libraryTags.filter { $0.label.localizedCaseInsensitiveContains(text) }.map { $0.catalogID(in: group) }
    }

    private func update(_ edit: (inout EntityRecords) -> Void) throws {
        guard loadError == nil, let file else { throw CocoaError(.fileWriteUnknown) }
        var next = records
        edit(&next)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: file, options: [.atomic])
        records = next
    }
}

private extension EntityStore {
    var sortedPeople: [PersonRecord] {
        records.people.sorted {
            entityOrder($0.birth.value, $1.birth.value, $0.name, $1.name, $0.id, $1.id)
        }
    }

    var sortedFamilies: [FamilyRecord] {
        records.families.sorted {
            entityOrder($0.creation.value, $1.creation.value, $0.name, $1.name, $0.id, $1.id)
        }
    }

    var sortedHouses: [HouseRecord] {
        records.houses.sorted {
            entityOrder($0.moveIn.value, $1.moveIn.value, $0.name, $1.name, $0.id, $1.id)
        }
    }

    var sortedEvents: [EventRecord] {
        records.events.sorted {
            entityOrder($0.date.value, $1.date.value, $0.description, $1.description, $0.id, $1.id)
        }
    }

    var houseTagChoices: [EntityLibraryTag] {
        libraryTags.filter { $0.category == .person || $0.category == .family }
    }
}

private enum EntityRoute: Hashable {
    case person(UUID), family(UUID), house(UUID)
}

struct EntitiesTab: View {
    private enum Category: String, CaseIterable { case people = "People", families = "Families", houses = "Houses" }

    private enum Editor: Identifiable {
        case person(PersonRecord), family(FamilyRecord), house(HouseRecord), membership

        var id: String {
            switch self {
            case .person(let person): return person.id.uuidString
            case .family(let family): return family.id.uuidString
            case .house(let house): return house.id.uuidString
            case .membership: return "membership"
            }
        }
    }

    let openSettings: () -> Void
    @ObservedObject var store: EntityStore
    @ObservedObject var library: GroupLibrary
    @State private var category: Category = .people
    @State private var editor: Editor?
    @State private var path: [EntityRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Picker("Entity type", selection: $category) {
                    ForEach(Category.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                if let error = store.loadError {
                    ContentUnavailableView("Couldn’t load entities", systemImage: "exclamationmark.circle",
                                           description: Text(error))
                } else {
                    switch category {
                    case .people: peopleList
                    case .families: familiesList
                    case .houses: housesList
                    }
                }
            }
            .navigationTitle("Entities")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Add person", systemImage: "person.badge.plus") { editor = .person(PersonRecord()) }
                        Button("Add family", systemImage: "person.2.badge.plus") { editor = .family(FamilyRecord()) }
                        Button("Add house", systemImage: "house") { editor = .house(HouseRecord()) }
                        Button("Add person to family", systemImage: "link.badge.plus") { editor = .membership }
                            .disabled(store.records.people.isEmpty || store.records.families.isEmpty)
                    } label: {
                        Label("Add entity", systemImage: "plus")
                    }
                    .disabled(store.loadError != nil)
                }
                AppSettingsToolbar(open: openSettings)
            }
            .navigationDestination(for: EntityRoute.self) { route in
                EntityRecordPage(route: route, store: store, library: library) {
                    if path.last == route { path.removeLast() }
                }
            }
            .sheet(item: $editor) { editor in
                switch editor {
                case .person(let record):
                    PersonEditor(record: record, isNew: true, save: {
                        try store.save($0)
                        category = .people
                    }, delete: {})
                case .family(let record):
                    FamilyEditor(record: record, members: [], people: store.sortedPeople, isNew: true, save: {
                        try store.save($0, people: $1)
                        category = .families
                    }, delete: {})
                case .house(let record):
                    HouseEditor(record: record, tags: store.houseTagChoices, isNew: true, save: {
                        try store.save($0)
                        category = .houses
                    })
                case .membership:
                    MembershipEditor(people: store.sortedPeople, families: store.sortedFamilies, existing: store.records.memberships) {
                        try store.add(person: $0, to: $1)
                        category = .families
                    }
                }
            }
        }
    }





    private var peopleList: some View {
        List(store.sortedPeople) { person in
            NavigationLink(value: EntityRoute.person(person.id)) {
                entityRow(person.name, icon: "person.crop.circle", date: person.birth, muted: person.status == .passedAway)
            }
        }
        .overlay {
            if store.sortedPeople.isEmpty { ContentUnavailableView("No people", systemImage: "person.crop.circle") }
        }
    }

    private var familiesList: some View {
        List(store.sortedFamilies) { family in
            NavigationLink(value: EntityRoute.family(family.id)) {
                entityRow(family.name, icon: "person.2", date: family.creation, muted: family.status == .noLongerExists)
            }
        }
        .overlay {
            if store.sortedFamilies.isEmpty { ContentUnavailableView("No families", systemImage: "person.2") }
        }
    }



    private var housesList: some View {
        let houses = store.sortedHouses
        return List(houses) { house in
            NavigationLink(value: EntityRoute.house(house.id)) {
                entityRow(house.name, icon: "house", date: house.moveIn, muted: house.status == .noLongerHolding)
            }
        }
        .overlay {
            if houses.isEmpty { ContentUnavailableView("No houses", systemImage: "house") }
        }
    }

    private func entityRow(_ name: String, icon: String, date: EntityDate, muted: Bool) -> some View {
        let mutedColor = Color(red: 0.6, green: 0.6, blue: 0.6)
        return HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(Color.accentColor).accessibilityHidden(true)
            Text(name).font(.subheadline).foregroundStyle(muted ? mutedColor : Color.primary)
                .lineLimit(1).layoutPriority(1)
            Spacer(minLength: 2)
            if let value = date.value {
                Text((date.accurate ? "" : "≈ ") + entityDateFormat.format(value))
                    .font(.caption).foregroundStyle(muted ? mutedColor : Color.secondary).lineLimit(1).fixedSize()
            }
        }
        .contentShape(Rectangle())
    }
}

private struct EntityRecordPage: View {
    let route: EntityRoute
    @ObservedObject var store: EntityStore
    @ObservedObject var library: GroupLibrary
    let onDelete: () -> Void
    @State private var editing = false

    var body: some View {
        information.sheet(isPresented: $editing) {
            switch route {
            case .person(let id):
                if let person = store.records.people.first(where: { $0.id == id }) {
                    PersonEditor(record: person, isNew: false, save: store.save, delete: {
                        try store.deletePerson(id)
                        onDelete()
                    })
                }
            case .family(let id):
                if let family = store.records.families.first(where: { $0.id == id }) {
                    let members = store.records.memberships.filter { $0.familyID == id }
                    FamilyEditor(record: family, members: Set(members.map(\.personID)), people: store.sortedPeople,
                                 isNew: false, save: store.save, delete: {
                        try store.deleteFamily(id)
                        onDelete()
                    })
                }
            case .house(let id):
                if let house = store.records.houses.first(where: { $0.id == id }) {
                    HouseEditor(record: house, tags: store.houseTagChoices, isNew: false, save: store.save)
                }
            }
        }
    }

    private var missingRecord: some View {
        ContentUnavailableView("Record unavailable", systemImage: "person.crop.circle.badge.questionmark")
    }

    @ViewBuilder
    private var information: some View {
        switch route {
        case .person(let id):
            if let person = store.records.people.first(where: { $0.id == id }) {
                let familyIDs = Set(store.records.memberships.filter { $0.personID == id }.map(\.familyID))
                EntityInformation(title: person.name, titleInContent: true, edit: { editing = true }) {
                    EntityInformationField(title: "Name in another language", value: person.otherName)
                    EntityInformationField(title: "Alias", value: person.alias)
                    EntityInformationField(title: "Gender", value: person.gender)
                    EntityInformationDate(title: "Date of Birth", date: person.birth)
                    EntityInformationDate(title: "Date of Death", date: person.death)
                    let tag = EntityLibraryTag(id: person.id, category: .person,
                                               alias: person.alias, fallback: person.name)
                    EntityMediaSections(library: library, tag: tag, identifierPrefix: "person")
                    if !person.bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Section("Bio") { Text(person.bio) }
                    }
                    if !familyIDs.isEmpty {
                        Section("Families") {
                            ForEach(store.sortedFamilies.filter { familyIDs.contains($0.id) }) { family in
                                NavigationLink(family.name, value: EntityRoute.family(family.id))
                            }
                        }
                    }
                }
            } else { missingRecord }
        case .family(let id):
            if let family = store.records.families.first(where: { $0.id == id }) {
                let personIDs = Set(store.records.memberships.filter { $0.familyID == id }.map(\.personID))
                let people = store.sortedPeople
                let members = people.filter { personIDs.contains($0.id) && $0.id != family.headID }
                    + people.filter { $0.id == family.headID }
                EntityInformation(title: family.name, titleInContent: true, edit: { editing = true }) {
                    Section {
                        EntityInformationField(title: "Family name in another language", value: family.otherName)
                        EntityInformationField(title: "Alias", value: family.alias)
                        EntityInformationDate(title: "Date Created", date: family.creation)
                        EntityInformationDate(title: "Date Vanished", date: family.disappearance)
                    } footer: {
                        Text("A family is formed when its first relationship begins and ends when its last relationship ends.")
                    }
                    let tag = EntityLibraryTag(id: family.id, category: .family,
                                               alias: family.alias, fallback: family.name)
                    EntityMediaSections(library: library, tag: tag, identifierPrefix: "family")
                    if !members.isEmpty {
                        Section {
                            ForEach(members) { person in
                                NavigationLink(person.name, value: EntityRoute.person(person.id))
                            }
                        } header: {
                            Text("Members")
                        } footer: {
                            Text("Members are listed from youngest to oldest. The family head appears last.")
                        }
                    }
                    if !family.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Section("Note") { Text(family.note) }
                    }
                }
            } else { missingRecord }
        case .house(let id):
            if let house = store.records.houses.first(where: { $0.id == id }) {
                EntityInformation(title: house.name, titleInContent: true, edit: { editing = true }) {
                    if !house.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Section("Address") { Text(house.address) }
                    }
                    EntityInformationField(title: "Name in another language", value: house.otherName)
                    if !house.otherAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Section("Address in another language") { Text(house.otherAddress) }
                    }
                    if let size = house.size {
                        LabeledContent("Size (sqft)", value: size.formatted())
                    }
                    LabeledContent("Holding Type", value: house.holdingType.rawValue)
                    LabeledContent("Status", value: house.status.rawValue)
                    EntityInformationDate(title: "Move-in Date", date: house.moveIn)
                    if house.status == .noLongerHolding {
                        EntityInformationDate(title: "Move-out Date", date: house.moveOut)
                    }
                    let tag = EntityLibraryTag(id: house.id, category: .house, alias: "", fallback: house.name)
                    EntityMediaSections(library: library, tag: tag, identifierPrefix: "house")
                    let applied = store.houseTagChoices.filter { house.tagIDs?.contains($0.id) == true }
                    let familyTags = applied.filter { $0.category == .family }
                    let personTags = applied.filter { $0.category == .person }
                    if !familyTags.isEmpty {
                        Section("Family tags") {
                            ForEach(familyTags) { NavigationLink($0.label, value: EntityRoute.family($0.id)) }
                        }
                    }
                    if !personTags.isEmpty {
                        Section("Person tags") {
                            ForEach(personTags) { NavigationLink($0.label, value: EntityRoute.person($0.id)) }
                        }
                    }
                    if !house.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Section("Note") { Text(house.note) }
                    }
                }
            } else { missingRecord }
        }
    }

}

struct EventTimelineTab: View {
    @ObservedObject var store: EntityStore
    @ObservedObject var library: GroupLibrary
    let openSettings: () -> Void
    @State private var path = NavigationPath()
    @State private var editing: EventRecord?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let error = store.loadError {
                    Text(error).foregroundStyle(.secondary)
                } else if store.sortedEvents.isEmpty {
                    ContentUnavailableView("No events", systemImage: "calendar")
                }
                ForEach(store.sortedEvents) { event in
                    NavigationLink(value: event.id) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.description).lineLimit(2)
                            if let value = event.date.value {
                                Text((event.date.accurate ? "" : "≈ ") + entityDateFormat.format(value))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Timeline")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add event", systemImage: "plus") {
                        editing = EventRecord(date: EntityDate(value: entityCalendar.startOfDay(for: Date())))
                    }
                    .labelStyle(.iconOnly)
                    .disabled(store.loadError != nil)
                }
                AppSettingsToolbar(open: openSettings)
            }
            .navigationDestination(for: UUID.self) { id in
                if let event = store.records.events.first(where: { $0.id == id }) {
                    let familyIDs = linkedFamilies(event.id)
                    let personIDs = linkedPeople(event.id)
                    EntityInformation(title: event.description,
                                      edit: { editing = event }) {
                        EntityInformationDate(title: "Date", date: event.date)
                        Section("Event description") { Text(event.description) }
                        EntityInformationField(title: "Alias", value: event.alias)
                        if let note = event.note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Section("Note") { Text(note) }
                        }
                        let tag = EntityLibraryTag(id: event.id, category: .event,
                                                   alias: event.alias, fallback: event.description)
                        EntityMediaSections(library: library, tag: tag, identifierPrefix: "event")
                        if !personIDs.isEmpty {
                            Section("People") {
                                ForEach(store.sortedPeople.filter { personIDs.contains($0.id) }) { person in
                                    NavigationLink(person.name, value: EntityRoute.person(person.id))
                                }
                            }
                        }
                        if !familyIDs.isEmpty {
                            Section("Families") {
                                ForEach(store.sortedFamilies.filter { familyIDs.contains($0.id) }) { family in
                                    NavigationLink(family.name, value: EntityRoute.family(family.id))
                                }
                            }
                        }
                    }
                }
            }
            .navigationDestination(for: EntityRoute.self) { route in
                EntityRecordPage(route: route, store: store, library: library) {
                    if !path.isEmpty { path.removeLast() }
                }
            }
            .sheet(item: $editing) { event in
                let isNew = !store.records.events.contains { $0.id == event.id }
                EventEditor(record: event, familyIDs: linkedFamilies(event.id), personIDs: linkedPeople(event.id),
                            families: store.sortedFamilies, people: store.sortedPeople, isNew: isNew, save: store.save) {
                    try store.deleteEvent(event.id)
                    if !path.isEmpty { path.removeLast() }
                }
            }
        }
    }

    private func linkedPeople(_ eventID: UUID) -> Set<UUID> {
        Set(store.records.eventPeople.lazy.filter { $0.eventID == eventID }.map(\.personID))
    }

    private func linkedFamilies(_ eventID: UUID) -> Set<UUID> {
        Set(store.records.eventFamilies.lazy.filter { $0.eventID == eventID }.map(\.familyID))
    }
}

private struct EventEditor: View {
    @State var record: EventRecord
    @State var familyIDs: Set<UUID>
    @State var personIDs: Set<UUID>
    let families: [FamilyRecord]
    let people: [PersonRecord]
    let isNew: Bool
    let save: (EventRecord, Set<UUID>, Set<UUID>) throws -> Void
    let delete: () throws -> Void

    var body: some View {
        EntityEditor(title: isNew ? "Add event" : "Edit event",
                     canSave: !record.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                     deletion: isNew ? nil : .init(title: "Delete event", action: delete)) {
            record.description = record.description.trimmingCharacters(in: .whitespacesAndNewlines)
            record.alias = record.alias.trimmingCharacters(in: .whitespacesAndNewlines)
            let note = record.note?.trimmingCharacters(in: .whitespacesAndNewlines)
            record.note = note?.isEmpty == false ? note : nil
            try save(record, familyIDs, personIDs)
        } content: {
            Section("Event") {
                TextField("Event description", text: $record.description, axis: .vertical)
                    .lineLimit(3...8)
                    .accessibilityIdentifier("event.description")
                TextField("Alias", text: $record.alias)
            }
            Section("Note") {
                TextField("Note", text: Binding(get: { record.note ?? "" }, set: { record.note = $0 }), axis: .vertical)
                    .lineLimit(3...8)
                    .accessibilityIdentifier("event.note")
            }
            EntityDateFields(title: "Date", date: $record.date)
            Section {
                NavigationLink {
                    List(people) { person in
                        Toggle(person.name, isOn: Binding(
                            get: { personIDs.contains(person.id) },
                            set: { included in
                                if included { personIDs.insert(person.id) }
                                else { personIDs.remove(person.id) }
                            }
                        ))
                    }
                    .navigationTitle("People")
                    .overlay {
                        if people.isEmpty { ContentUnavailableView("No people", systemImage: "person.crop.circle") }
                    }
                } label: {
                    LabeledContent("People", value: personIDs.count.formatted())
                }
            }
            Section("Families") {
                if families.isEmpty { Text("No families yet").foregroundStyle(.secondary) }
                ForEach(families) { family in
                    Toggle(family.name, isOn: Binding(
                        get: { familyIDs.contains(family.id) },
                        set: { included in
                            if included { familyIDs.insert(family.id) }
                            else { familyIDs.remove(family.id) }
                        }
                    ))
                }
            }
            EntityIdentifier(id: record.id)
        }
    }
}

private func entityOrder(_ firstDate: Date?, _ secondDate: Date?, _ firstName: String,
                         _ secondName: String, _ firstID: UUID, _ secondID: UUID) -> Bool {
    if firstDate != secondDate { return (firstDate ?? .distantPast) > (secondDate ?? .distantPast) }
    let order = firstName.localizedStandardCompare(secondName)
    return order == .orderedSame ? firstID.uuidString < secondID.uuidString : order == .orderedAscending
}

private let entityTimeZone = TimeZone(secondsFromGMT: 0)!
private let entityCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = entityTimeZone
    return calendar
}()
private let entityDateFormat = Date.FormatStyle(date: .abbreviated, time: .omitted,
                                                calendar: entityCalendar, timeZone: entityTimeZone)

private struct EntityMediaSections: View {
    @ObservedObject var library: GroupLibrary
    let tag: EntityLibraryTag
    let identifierPrefix: String

    var body: some View {
        let tagID = tag.catalogID(in: library.group)
        let photos = library.photosTagged(tagID)
        let documents = library.documentsTagged(tagID)
        if !photos.isEmpty {
            Section {
                NavigationLink {
                    EntityPhotosView(library: library, photos: photos, identifierPrefix: identifierPrefix)
                } label: {
                    Text("Photos and Videos")
                }
                .accessibilityIdentifier("\(identifierPrefix).photos")
            }
        }
        if !documents.isEmpty {
            Section {
                NavigationLink {
                    List(documents) { document in
                        NavigationLink {
                            DocumentDetailView(library: library, itemID: document.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(document.title ?? document.filename ?? "Document")
                                Text(document.dateText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .navigationTitle("Documents")
                    .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Text("Documents")
                }
                .accessibilityIdentifier("\(identifierPrefix).documents")
            }
        }
    }
}

private struct EntityPhotosView: View {
    @ObservedObject var library: GroupLibrary
    let photos: [ItemSummary]
    let identifierPrefix: String
    @State private var selectedMedia: ItemSummary?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 2)], spacing: 2) {
                ForEach(photos) { photo in
                    Button {
                        selectedMedia = photo
                    } label: {
                        Color(uiColor: .secondarySystemFill)
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                if let image = ThumbnailCache.image(root: library.directory, relative: photo.thumbnailPath ?? photo.originalPath) {
                                    Image(uiImage: image).resizable().scaledToFill().allowsHitTesting(false)
                                } else {
                                    Image(systemName: "photo").foregroundStyle(.secondary)
                                }
                            }
                            .overlay(alignment: .bottomLeading) {
                                if photo.kind == .video {
                                    VideoThumbnailBadge(library: library, item: photo)
                                }
                            }
                            .clipped()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("\(identifierPrefix).photo")
                    .accessibilityLabel(photo.title ?? photo.caption ?? (photo.kind == .video ? "Video" : "Photo"))
                }
            }
        }
        .navigationTitle("Photos and Videos")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $selectedMedia) { media in
            PhotoBrowser(library: library, itemID: media.id, audience: library.group.audience,
                         showsClose: true, selectedVideo: media.kind == .video ? media : nil,
                         galleryItems: photos) {
                selectedMedia = nil
            }
            .id(media.id)
        }
    }
}

private struct EntityInformation<Content: View>: View {
    let title: String
    var titleInContent = false
    let edit: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        List {
            if titleInContent {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("entity.information.title")
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            content()
        }
            .contentMargins(.top, titleInContent ? 8 : nil, for: .scrollContent)
            .navigationTitle(titleInContent ? "" : title)
            .navigationBarTitleDisplayMode(titleInContent ? .inline : .automatic)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Edit", action: edit) }
            }
    }
}

private struct EntityInformationField: View {
    let title: String
    let value: String

    var body: some View {
        if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            LabeledContent(title, value: value)
        }
    }
}

private struct EntityInformationDate: View {
    let title: String
    let date: EntityDate

    var body: some View {
        if let value = date.value {
            LabeledContent(date.accurate ? title : title + " (estimated)", value: entityDateFormat.format(value))
        }
    }
}

private struct EntityDateFields: View {
    let title: String
    @Binding var date: EntityDate

    var body: some View {
        Section(title) {
            Toggle("Set date", isOn: Binding(
                get: { date.value != nil },
                set: { date.value = $0 ? entityCalendar.startOfDay(for: Date()) : nil }
            ))
            if date.value != nil {
                DatePicker(title, selection: Binding(
                    get: { date.value ?? entityCalendar.startOfDay(for: Date()) },
                    set: { date.value = entityCalendar.startOfDay(for: $0) }
                ), displayedComponents: .date)
                .environment(\.calendar, entityCalendar)
                .environment(\.timeZone, entityTimeZone)
            }
            Toggle("Accurate", isOn: $date.accurate)
                .accessibilityLabel("\(title) accurate")
        }
    }
}

private struct PersonEditor: View {
    @State var record: PersonRecord
    let isNew: Bool
    let save: (PersonRecord) throws -> Void
    let delete: () throws -> Void

    private var gender: Binding<PersonRecord.Gender?> {
        Binding {
            let saved = record.gender.trimmingCharacters(in: .whitespacesAndNewlines)
            return PersonRecord.Gender.allCases.first { $0.rawValue.caseInsensitiveCompare(saved) == .orderedSame }
        } set: { selection in
            if let selection { record.gender = selection.rawValue }
        }
    }

    var body: some View {
        EntityEditor(title: isNew ? "Add person" : "Edit person",
                     canSave: !record.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                     deletion: isNew ? nil : .init(title: "Delete person", action: delete)) {
            record.name = record.name.trimmingCharacters(in: .whitespacesAndNewlines)
            try save(record)
        } content: {
            Section("Person") {
                TextField("Name", text: $record.name)
                TextField("Name in another language", text: $record.otherName)
                TextField("Alias", text: $record.alias)
                Picker("Status", selection: $record.status) {
                    ForEach(PersonRecord.Status.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Gender")
                    Picker("Gender", selection: gender) {
                        ForEach(PersonRecord.Gender.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(Optional(option))
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            EntityDateFields(title: "Date of birth", date: $record.birth)
            EntityDateFields(title: "Date of death", date: $record.death)
            Section("Bio") {
                TextField("Bio", text: $record.bio, axis: .vertical).lineLimit(3...8)
            }
            EntityIdentifier(id: record.id)
        }
    }
}

private struct FamilyEditor: View {
    @State var record: FamilyRecord
    @State var members: Set<UUID>
    let people: [PersonRecord]
    let isNew: Bool
    let save: (FamilyRecord, Set<UUID>) throws -> Void
    let delete: () throws -> Void

    var body: some View {
        EntityEditor(title: isNew ? "Add family" : "Edit family",
                     canSave: !record.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                     deletion: isNew ? nil : .init(title: "Delete family", action: delete)) {
            record.name = record.name.trimmingCharacters(in: .whitespacesAndNewlines)
            try save(record, members)
        } content: {
            Section("Family") {
                TextField("Family name", text: $record.name)
                TextField("Family name in another language", text: $record.otherName)
                TextField("Alias", text: $record.alias)
                Picker("Status", selection: $record.status) {
                    ForEach(FamilyRecord.Status.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Family Head", selection: $record.headID) {
                    Text("None").tag(nil as UUID?)
                    ForEach(people) { person in
                        Text(person.name).tag(Optional(person.id))
                    }
                }
            }
            EntityDateFields(title: "Date created", date: $record.creation)
            EntityDateFields(title: "Date vanished", date: $record.disappearance)
            Section("Note") {
                TextField("Note", text: $record.note, axis: .vertical).lineLimit(3...8)
            }
            Section("Members") {
                if people.isEmpty { Text("No people yet").foregroundStyle(.secondary) }
                ForEach(people) { person in
                    Toggle(person.name, isOn: Binding(
                        get: { members.contains(person.id) || record.headID == person.id },
                        set: { included in
                            if included { members.insert(person.id) }
                            else { members.remove(person.id) }
                        }
                    ))
                    .disabled(record.headID == person.id)
                }
            }
            EntityIdentifier(id: record.id)
        }
    }
}

private struct HouseEditor: View {
    @State var record: HouseRecord
    @State private var sizeText: String
    let tags: [EntityLibraryTag]
    let isNew: Bool
    let save: (HouseRecord) throws -> Void

    init(record: HouseRecord, tags: [EntityLibraryTag], isNew: Bool, save: @escaping (HouseRecord) throws -> Void) {
        _record = State(initialValue: record)
        _sizeText = State(initialValue: record.size?.formatted(.number.grouping(.never).precision(.significantDigits(1...17))) ?? "")
        self.tags = tags
        self.isNew = isNew
        self.save = save
    }

    private var name: String { record.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var size: Double? {
        guard let value = try? FloatingPointFormatStyle<Double>.number.parseStrategy.parse(sizeText),
              value.isFinite, value > 0 else { return nil }
        return value
    }

    var body: some View {
        EntityEditor(title: isNew ? "Add house" : "Edit house",
                     canSave: !name.isEmpty && (sizeText.isEmpty || size != nil)) {
            record.name = name
            record.size = size
            try save(record)
        } content: {
            Section("House") {
                TextField("House name", text: $record.name)
                TextField("Address", text: $record.address, axis: .vertical).lineLimit(2...5)
                TextField("Name in another language", text: $record.otherName)
                TextField("Address in another language", text: $record.otherAddress, axis: .vertical).lineLimit(2...5)
                TextField("Size (sqft)", text: $sizeText).keyboardType(.decimalPad)
                if !sizeText.isEmpty && size == nil {
                    Text("Enter a size greater than zero.").font(.footnote).foregroundStyle(.secondary)
                }
                Picker("Holding Type", selection: $record.holdingType) {
                    ForEach(HouseRecord.HoldingType.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Status", selection: $record.status) {
                    ForEach(HouseRecord.Status.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            EntityDateFields(title: "Move-in Date", date: $record.moveIn)
            if record.status == .noLongerHolding {
                EntityDateFields(title: "Move-out Date", date: $record.moveOut)
            }
            Section("Note") {
                TextField("Note", text: $record.note, axis: .vertical).lineLimit(3...8)
            }
            ForEach([EntityLibraryTag.Category.person, .family], id: \.self) { category in
                Section(category.rawValue + "s") {
                    let choices = tags.filter { $0.category == category }
                    if choices.isEmpty {
                        Text(category == .person ? "No people yet" : "No families yet")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(choices) { tag in
                        Toggle(tag.label, isOn: Binding(
                            get: { record.tagIDs?.contains(tag.id) == true },
                            set: { enabled in
                                var selection = record.tagIDs ?? []
                                if enabled { selection.insert(tag.id) }
                                else { selection.remove(tag.id) }
                                record.tagIDs = selection
                            }
                        ))
                    }
                }
            }
            EntityIdentifier(id: record.id)
        }
    }
}

private struct MembershipEditor: View {
    let people: [PersonRecord]
    let families: [FamilyRecord]
    let existing: Set<FamilyMembership>
    let save: (UUID, UUID) throws -> Void
    @State private var person: UUID?
    @State private var family: UUID?

    private var available: [PersonRecord] {
        guard let family else { return [] }
        return people.filter { !existing.contains(.init(personID: $0.id, familyID: family)) }
    }

    var body: some View {
        EntityEditor(title: "Add person to family", canSave: person != nil && family != nil) {
            if let person, let family { try save(person, family) }
        } content: {
            Picker("Family", selection: $family) {
                Text("Choose a family").tag(nil as UUID?)
                ForEach(families) { Text($0.name).tag(Optional($0.id)) }
            }
            Picker("Person", selection: $person) {
                Text("Choose a person").tag(nil as UUID?)
                ForEach(available) { Text($0.name).tag(Optional($0.id)) }
            }
            .disabled(family == nil || available.isEmpty)
            if family != nil && available.isEmpty {
                Text("Everyone is already in this family.").foregroundStyle(.secondary)
            }
        }
        .onChange(of: family) { _, _ in person = nil }
    }
}

private struct EntityIdentifier: View {
    let id: UUID

    var body: some View {
        Section("ID") {
            Text(id.uuidString).font(.footnote.monospaced()).textSelection(.enabled)
        }
    }
}

private struct EntityDeletion {
    let title: String
    let action: () throws -> Void
}

private struct EntityEditor<Content: View>: View {
    let title: String
    let canSave: Bool
    var deletion: EntityDeletion? = nil
    let save: () throws -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDeletion = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                content()
                if let deletion {
                    Section {
                        Button(deletion.title, role: .destructive) { confirmingDeletion = true }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .alert(deletion.map { $0.title + "?" } ?? "Delete record?", isPresented: $confirmingDeletion) {
                if let deletion {
                    Button(deletion.title, role: .destructive) {
                        do {
                            try deletion.action()
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the record and its links from this device.")
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try save()
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
