/// Why a line has no result, in words for the user.
public struct MathError: Error, Equatable, Sendable {
    public let message: String
    /// Names the user could define with a number, in the order they appear.
    public var undefined: [String] = []

    public init(_ message: String, undefined: [String] = []) {
        self.message = message
        self.undefined = undefined
    }
}
