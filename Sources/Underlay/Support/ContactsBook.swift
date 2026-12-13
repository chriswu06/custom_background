@preconcurrency import Contacts
import Foundation
import UnderlayCore

/// The names from the user's contacts, for Messages and Calls. Only names, numbers and email addresses are read, and only kept in memory.
@MainActor @Observable
final class ContactsBook {
    private(set) var names = ContactNames.none
    private(set) var access = ContactsBook.currentAccess

    @ObservationIgnored private let isDemo: Bool
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    static var currentAccess: CNAuthorizationStatus { CNContactStore.authorizationStatus(for: .contacts) }

    private static var instance: ContactsBook?

    static func shared(isDemo: Bool) -> ContactsBook {
        if let instance { return instance }
        let book = ContactsBook(isDemo: isDemo)
        instance = book
        return book
    }

    private init(isDemo: Bool) {
        self.isDemo = isDemo
        if isDemo {
            names = DemoMessages.names
            access = .authorized
            return
        }
        observer = NotificationCenter.default.addObserver(forName: .CNContactStoreDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    /// macOS asks the user, once.
    func ask() {
        guard !isDemo else { return }
        Task {
            _ = try? await CNContactStore().requestAccess(for: .contacts)
            refresh()
        }
    }

    /// Reads them again, if that is allowed. Never asks.
    func refresh() {
        guard !isDemo else { return }
        access = Self.currentAccess
        guard access == .authorized else { return }
        Task {
            guard let people = await Self.read() else { return }
            let found = ContactNames(people)
            guard found != names else { return }
            names = found
        }
    }

    private nonisolated static func read() async -> [ContactNames.Person]? {
        await Task.detached(priority: .utility) {
            let keys: [any CNKeyDescriptor] = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName), CNContactOrganizationNameKey as NSString,
                                               CNContactPhoneNumbersKey as NSString, CNContactEmailAddressesKey as NSString]
            var people: [ContactNames.Person] = []
            do {
                try CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
                    let name = CNContactFormatter.string(from: contact, style: .fullName) ?? contact.organizationName
                    people.append(.init(name: name, addresses: contact.phoneNumbers.map(\.value.stringValue) + contact.emailAddresses.map { $0.value as String }))
                }
            } catch { return nil }
            return people
        }.value
    }
}
