import Foundation

public struct User: Sendable, Equatable, Codable {
    public var id: String
    public var username: String
    public var isAdmin: Bool
    public var createdAt: Date
}

public enum TokenKind: String, Sendable, Codable {
    /// A browser session (admin and account pages).
    case session
    /// An app on a device, for sync.
    case device
    /// An assistant, for MCP (prompt 30).
    case mcp
}

public enum TokenScope: String, Sendable, Codable, CaseIterable {
    case read
    case write
}

public struct TokenInfo: Sendable, Equatable {
    public var id: String
    public var userID: String
    public var kind: TokenKind
    public var scope: TokenScope
    public var name: String
    public var createdAt: Date
    public var lastUsedAt: Date?
}

public struct InviteInfo: Sendable, Equatable {
    /// Short, not secret: names the invite in the admin UI.
    public var id: String
    public var createdAt: Date
    public var expiresAt: Date
    public var makesAdmin: Bool
}

/// A signed-in request: who, and with which token.
public struct Authenticated: Sendable {
    public var user: User
    public var token: TokenInfo
}

public enum StoreError: Error, Equatable, CustomStringConvertible {
    case usernameTaken
    case invalidUsername
    case weakPassword
    case longPassword
    case inviteInvalid
    case notFound
    case lastAdmin

    public var description: String {
        switch self {
        case .usernameTaken: "That username is taken."
        case .invalidUsername: "Usernames are 1–32 characters: letters, digits, dots, dashes and underscores."
        case .weakPassword: "Passwords need at least 8 characters."
        case .longPassword: "Passwords can be at most 72 bytes (about 72 letters, fewer with emoji)."
        case .inviteInvalid: "This invite link has expired or was already used."
        case .notFound: "Not found."
        case .lastAdmin: "The server needs at least one administrator."
        }
    }
}

/// A change an assistant made over MCP, as the Account page lists it.
public struct AssistantChange: Sendable, Equatable {
    public var id: String
    public var tokenName: String
    public var summary: String
    public var createdAt: Date
    public var undoneAt: Date?
}
