import Foundation

/// The names that belong to phone numbers and email addresses.
public struct ContactNames: Equatable, Sendable {
    public struct Person: Equatable, Sendable {
        public let name: String
        public let addresses: [String]

        public init(name: String, addresses: [String]) {
            self.name = name
            self.addresses = addresses
        }
    }

    public let people: [Person]
    /// By the whole number or address as it is in Contacts.
    private var names: [String: String] = [:]
    /// By an international number without its country code, for texts and calls that came without one.
    private var national: [String: String] = [:]

    public static let none = ContactNames([])

    public init(_ people: [Person]) {
        self.people = people
        for person in people where !person.name.isEmpty {
            for address in person.addresses {
                guard let key = Self.key(address) else { continue }
                if names[key] == nil { names[key] = person.name }
                guard address.hasPrefix("+") else { continue }
                for rest in Self.withoutCountry(key) where national[rest] == nil { national[rest] = person.name }
            }
        }
    }

    /// Only the digits of a number. National numbers of many countries begin with a 0 that the international form leaves out.
    static func key(_ address: String) -> String? {
        if address.contains("@") { return address.lowercased() }
        var digits = address.filter { $0.isASCII && $0.isNumber }
        if !address.hasPrefix("+"), digits.count > 8, digits.hasPrefix("0") { digits.removeFirst(digits.hasPrefix("00") ? 2 : 1) }
        return digits.isEmpty ? nil : digits
    }

    /// A country code has one to three digits. Short numbers, such as a bank's, are left alone.
    private static func withoutCountry(_ digits: String) -> [String] {
        (1...3).map { String(digits.dropFirst($0)) }.filter { $0.count >= 8 }
    }

    public func name(for address: String) -> String? {
        guard let key = Self.key(address) else { return nil }
        if let name = names[key] ?? national[key] { return name }
        return address.hasPrefix("+") ? Self.withoutCountry(key).lazy.compactMap { names[$0] }.first : nil
    }

    /// The name, or else the address in a form that is easy to read.
    public func title(for address: String) -> String { name(for: address) ?? Self.readable(address) }

    /// Only American numbers are grouped, as others differ from country to country.
    public static func readable(_ address: String) -> String {
        guard address.hasPrefix("+1"), address.count == 12, address.dropFirst().allSatisfy(\.isNumber) else { return address }
        let digits = Array(address.dropFirst(2)).map(String.init)
        return "+1 (\(digits[0..<3].joined())) \(digits[3..<6].joined())-\(digits[6...].joined())"
    }
}
