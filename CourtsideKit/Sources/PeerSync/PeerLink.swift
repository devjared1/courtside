import Foundation
import Network
import StatKit

/// One encrypted connection to another phone. Everything happens on the main queue.
@MainActor
public final class PeerLink {
    public enum CloseReason: Equatable, Sendable {
        /// We closed it.
        case local
        /// The handshake failed, which is what a wrong code looks like.
        case wrongCode
        case timedOut
        case lost
        /// The other phone sent something this version cannot read.
        case unreadable
    }

    public var onReady: (() -> Void)?
    public var onMessage: ((PeerMessage) -> Void)?
    /// Called once, whatever ended the connection.
    public var onClose: ((CloseReason) -> Void)?

    private let connection: NWConnection
    private var isReady = false
    private var isClosed = false

    init(_ connection: NWConnection) {
        self.connection = connection
    }

    public convenience init(to endpoint: NWEndpoint, code: String) {
        self.init(NWConnection(to: endpoint, using: PeerSecurity.parameters(code: code)))
    }

    /// Set the callbacks first.
    public func start(timeout: TimeInterval = 10) {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.stateChanged(state) }
        }
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isReady else { return }
                self.finish(.timedOut)
            }
        }
    }

    public func close() { finish(.local) }

    public func send(_ message: PeerMessage) {
        guard isReady, !isClosed else { return }
        guard let data = try? Frame.encode(message) else {
            assertionFailure("a message could not be encoded")
            return
        }
        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            guard error != nil else { return }
            MainActor.assumeIsolated { self?.finish(.lost) }
        })
    }

    private func stateChanged(_ state: NWConnection.State) {
        switch state {
        case .ready:
            guard !isReady, !isClosed else { return }
            isReady = true
            onReady?()
            receiveHeader()
        case .waiting(let error), .failed(let error):
            if case .tls = error, !isReady {
                finish(.wrongCode)
            } else if case .failed = state {
                finish(.lost)
            }
            // Otherwise it is waiting for a network path and may still connect before the timeout.
        case .cancelled:
            finish(.lost)
        default:
            break
        }
    }

    private func receiveHeader() {
        receive(Frame.headerSize) { link, header in
            guard let length = Frame.bodyLength(header) else { return link.finish(.unreadable) }
            link.receive(length) { link, body in
                guard let message = try? Frame.decode(body) else { return link.finish(.unreadable) }
                link.onMessage?(message)
                link.receiveHeader()
            }
        }
    }

    private func receive(_ count: Int, then handle: @escaping @MainActor (PeerLink, Data) -> Void) {
        guard !isClosed else { return }
        connection.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, _, _ in
            MainActor.assumeIsolated {
                guard let self, !self.isClosed else { return }
                guard let data, data.count == count else { return self.finish(.lost) }
                handle(self, data)
            }
        }
    }

    private func finish(_ reason: CloseReason) {
        guard !isClosed else { return }
        isClosed = true
        connection.cancel()
        let onClose = self.onClose
        onReady = nil
        onMessage = nil
        self.onClose = nil
        onClose?(reason)
    }
}
