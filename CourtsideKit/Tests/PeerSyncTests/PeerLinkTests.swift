import Network
import StatKit
import XCTest
@testable import PeerSync

/// Two ends of a real encrypted connection, over loopback instead of between phones.
@MainActor
final class PeerLinkTests: XCTestCase {
    private var listener: PeerListener?
    private var links: [PeerLink] = []

    override func tearDown() async throws {
        links.forEach { $0.close() }
        links = []
        listener?.stop()
        listener = nil
    }

    private func listen(code: String, onLink: @escaping (PeerLink) -> Void) async throws -> NWEndpoint {
        let listener = try PeerListener(gameID: UUID(), title: "Test", code: code, announce: false)
        self.listener = listener
        let listening = expectation(description: "listening")
        var port: NWEndpoint.Port?
        listener.onListening = {
            port = $0
            listening.fulfill()
        }
        listener.onLink = { [weak self] link in
            self?.links.append(link)
            onLink(link)
        }
        listener.start()
        await fulfillment(of: [listening], timeout: 10)
        return .hostPort(host: "127.0.0.1", port: try XCTUnwrap(port))
    }

    func testMessagesCrossInBothDirections() async throws {
        var game = Game(us: GameTeam(name: "Hawks"), them: GameTeam(name: "Bears"))
        for _ in 0..<400 { game.record(.twoMade, side: .us, playerID: nil, deviceID: UUID()) }
        let snapshot = PeerMessage.snapshot(game)
        let patch = PeerMessage.patch(game.record(.steal, side: .them, playerID: nil, deviceID: UUID()))
        let hello = PeerMessage.hello(PeerHello(deviceID: UUID(), side: .them))

        let hostGotAll = expectation(description: "host received")
        let guestGotAll = expectation(description: "guest received")
        var hostReceived: [PeerMessage] = []
        var guestReceived: [PeerMessage] = []

        let endpoint = try await listen(code: "123456") { link in
            link.onReady = { [weak link] in
                link?.send(snapshot)
                link?.send(patch)
            }
            link.onMessage = {
                hostReceived.append($0)
                if hostReceived.count == 1 { hostGotAll.fulfill() }
            }
            link.start()
        }
        let guest = PeerLink(to: endpoint, code: "123456")
        links.append(guest)
        guest.onReady = { [weak guest] in guest?.send(hello) }
        guest.onMessage = {
            guestReceived.append($0)
            if guestReceived.count == 2 { guestGotAll.fulfill() }
        }
        guest.start()

        await fulfillment(of: [hostGotAll, guestGotAll], timeout: 15)
        XCTAssertEqual(hostReceived, [hello])
        XCTAssertEqual(guestReceived, [snapshot, patch])
    }

    func testWrongCodeIsRefused() async throws {
        let closed = expectation(description: "closed")
        let endpoint = try await listen(code: "123456") { link in
            link.onReady = { XCTFail("the host accepted a wrong code") }
            link.start()
        }
        let guest = PeerLink(to: endpoint, code: "654321")
        links.append(guest)
        var reason: PeerLink.CloseReason?
        guest.onReady = { XCTFail("connected with a wrong code") }
        guest.onClose = {
            reason = $0
            closed.fulfill()
        }
        guest.start()
        await fulfillment(of: [closed], timeout: 15)
        XCTAssertEqual(reason, .wrongCode)
    }

    func testClosingOneEndClosesTheOther() async throws {
        let closed = expectation(description: "closed")
        let endpoint = try await listen(code: "1") { link in
            link.onReady = { [weak link] in link?.close() }
            link.start()
        }
        let guest = PeerLink(to: endpoint, code: "1")
        links.append(guest)
        guest.onClose = { _ in closed.fulfill() }
        guest.start()
        await fulfillment(of: [closed], timeout: 15)
    }

    func testFrameLengths() throws {
        let message = PeerMessage.hello(PeerHello(deviceID: UUID(), side: .us))
        let data = try Frame.encode(message)
        XCTAssertEqual(Frame.bodyLength(data.prefix(4)), data.count - 4)
        XCTAssertEqual(try Frame.decode(data.dropFirst(4)), message)
        XCTAssertNil(Frame.bodyLength(Data([0, 0, 0, 0])))
        XCTAssertNil(Frame.bodyLength(Data([255, 255, 255, 255])))
    }
}
