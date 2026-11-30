import Foundation

/// A node of the context tree (e.g. "Home", "Home/Office").
public struct ContextItem: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    /// Parent context; `nil` for top-level contexts.
    public var parentID: UUID?
    public var name: String
    /// Tint used for the menu-bar icon and context lists.
    public var iconColor: CZColorToken

    public init(id: UUID = UUID(), parentID: UUID? = nil, name: String, iconColor: CZColorToken = .blue) {
        self.id = id
        self.parentID = parentID
        self.name = name
        self.iconColor = iconColor
    }
}
