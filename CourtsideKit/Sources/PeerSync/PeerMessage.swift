import Foundation
import StatKit

/// What the two phones say to each other.
public enum PeerMessage: Codable, Hashable, Sendable {
    /// First on every connection, and again when a phone switches which team it is tracking.
    case hello(PeerHello)
    /// The whole game. Both phones send theirs on connecting, which is how they catch up.
    case snapshot(Game)
    /// One change, sent as it happens.
    case patch(GamePatch)
    /// The host already has a second tracker and is turning this phone away.
    case busy
}

public struct PeerHello: Codable, Hashable, Sendable {
    /// Raise this when an older app could not read the messages.
    /// 2 added blocks.
    public static let currentVersion = 2

    public var version: Int
    public var deviceID: UUID
    public var side: Side

    public init(version: Int = PeerHello.currentVersion, deviceID: UUID, side: Side) {
        self.version = version
        self.deviceID = deviceID
        self.side = side
    }
}

/// Messages travel as JSON with the length in front, four bytes, most significant first.
enum Frame {
    static let headerSize = 4
    /// Far beyond any real game. Stops a bad length from asking for gigabytes.
    static let maximumBody = 8 * 1024 * 1024

    static func encode(_ message: PeerMessage) throws -> Data {
        let body = try JSONEncoder().encode(message)
        let length = UInt32(body.count)
        var data = Data([24, 16, 8, 0].map { UInt8(truncatingIfNeeded: length >> UInt32($0)) })
        data.append(body)
        return data
    }

    /// Nil when the header is not a length we accept.
    static func bodyLength(_ header: Data) -> Int? {
        guard header.count == headerSize else { return nil }
        let length = header.reduce(0) { $0 << 8 | Int($1) }
        return (1...maximumBody).contains(length) ? length : nil
    }

    static func decode(_ body: Data) throws -> PeerMessage {
        try JSONDecoder().decode(PeerMessage.self, from: body)
    }
}
