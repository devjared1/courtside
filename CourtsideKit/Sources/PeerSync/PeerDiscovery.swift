import Foundation
import Network

/// Announces a game to nearby phones and accepts their connections.
@MainActor
public final class PeerListener {
    /// A phone connected. It has not proved it knows the code until the link is ready.
    public var onLink: ((PeerLink) -> Void)?
    public var onFailure: ((String) -> Void)?
    /// Called with the port once listening.
    public var onListening: ((NWEndpoint.Port) -> Void)?

    private let listener: NWListener

    /// - Parameter announce: false in tests, where the port is used directly.
    public init(gameID: UUID, title: String, code: String, announce: Bool = true) throws {
        listener = try NWListener(using: PeerSecurity.parameters(code: code))
        if announce {
            // Bonjour names are limited to 63 bytes, so the full title goes in the TXT record.
            let record = NWTXTRecord(["game": gameID.uuidString, "title": String(title.prefix(60))])
            listener.service = NWListener.Service(
                name: "Courtside \(gameID.uuidString.prefix(8))", type: PeerSecurity.serviceType, txtRecord: record
            )
        }
    }

    public func start() {
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated {
                guard let onLink = self?.onLink else { return connection.cancel() }
                onLink(PeerLink(connection))
            }
        }
        listener.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch state {
                case .ready:
                    if let port = self.listener.port { self.onListening?(port) }
                case .waiting(let error), .failed(let error):
                    self.onFailure?(error.localizedDescription)
                default:
                    break
                }
            }
        }
        listener.start(queue: .main)
    }

    public func stop() {
        onLink = nil
        onFailure = nil
        onListening = nil
        listener.cancel()
    }
}

/// A game another phone nearby is sharing.
public struct NearbyGame: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let endpoint: NWEndpoint
}

/// Looks for shared games nearby.
@MainActor
public final class PeerBrowser {
    public var onChange: (([NearbyGame]) -> Void)?
    /// Most often the user has turned off Local Network access for the app.
    public var onFailure: ((String) -> Void)?

    private let browser: NWBrowser

    public init() {
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        browser = NWBrowser(for: .bonjourWithTXTRecord(type: PeerSecurity.serviceType, domain: nil), using: parameters)
    }

    public func start() {
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated { self?.onChange?(PeerBrowser.games(in: results)) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .waiting(let error), .failed(let error): self?.onFailure?(error.localizedDescription)
                default: break
                }
            }
        }
        browser.start(queue: .main)
    }

    public func stop() {
        onChange = nil
        onFailure = nil
        browser.cancel()
    }

    private static func games(in results: Set<NWBrowser.Result>) -> [NearbyGame] {
        let games: [NearbyGame] = results.compactMap { result in
            guard case .bonjour(let record) = result.metadata, let id = record["game"].flatMap(UUID.init(uuidString:))
            else { return nil }
            return NearbyGame(id: id, title: record["title"] ?? "Game", endpoint: result.endpoint)
        }
        return games.sorted { $0.title < $1.title }
    }
}
