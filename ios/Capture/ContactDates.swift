import Contacts
import PhoneCore

/// His contacts' birthdays, read from this phone's address book each time and kept in memory only (`Person`). Nothing here writes a name or a date, nor a log.
enum ContactDates {
    private static let key = "cumplesDeContactos"
    /// What he said when it was offered. nil: not yet.
    static var wanted: Bool? { get { Place.shared?.object(forKey: key) as? Bool } set { Place.shared?.set(newValue, forKey: key) } }
    /// Only once: with a no, or with iOS's answer, it is not offered again. The app closed with iOS's question in front, nobody has answered.
    static var offered: Bool { invented != nil ? wanted == nil : wanted != false && CNContactStore.authorizationStatus(for: .contacts) == .notDetermined }

    static var allowed: Bool { invented != nil || [.authorized, .limited].contains(CNContactStore.authorizationStatus(for: .contacts)) }
    /// iOS asks him then, and not before.
    static func allow() async {
        wanted = true
        if invented == nil { _ = try? await CNContactStore().requestAccess(for: .contacts) }
    }
    /// nil: they could not be read now, and what was already said of them stays. Empty: he does not want them, or has taken the permission away in Ajustes.
    static func read() async -> [Reminder]? {
        guard wanted == true else { return [] }
        if let invented { return Person.reminders(invented, now: Place.now, Place.calendar) }
        // «Compartir» is another process, without permission of its own: the app does it when it wakes.
        guard !Bundle.main.bundlePath.hasSuffix(".appex") else { return nil }
        guard allowed else { return [] }
        let now = Place.now, calendar = Place.calendar
        return await Task.detached(priority: .utility) {
            var all: [Person] = []; let fields = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactNicknameKey, CNContactBirthdayKey, CNContactTypeKey] as [CNKeyDescriptor]
            do {
                try CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: fields)) { one, _ in
                    guard one.contactType == .person, let month = one.birthday?.month, let day = one.birthday?.day else { return }
                    let name = [one.givenName, one.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                    all.append(Person(id: one.identifier, name: name.isEmpty ? one.nickname : name, month: month, day: day))
                }
            } catch { return nil }
            return Person.reminders(all, now: now, calendar)
        }.value
    }

    #if DEBUG || MEDIR
    /// «-contactos "Marta Ruiz=12-30,Luis=1-4"»: made up, for the flows; iOS is not asked nor read.
    private static var invented: [Person]? {
        UserDefaults.standard.string(forKey: "contactos").map { $0.split(separator: ",").compactMap { one in
            let half = one.split(separator: "="), date = (half.last ?? "").split(separator: "-").compactMap { Int($0) }
            return half.count == 2 && date.count == 2 ? Person(id: String(half[0]), name: String(half[0]), month: date[0], day: date[1]) : nil
        } }
    }
    #else
    private static var invented: [Person]? { nil }
    #endif
}
