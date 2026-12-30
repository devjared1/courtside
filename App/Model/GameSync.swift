import Foundation
import Observation
import PeerSync
import StatKit

/// Keeps one game in step with a second phone. The phone that created the game is the host; the
/// other is the guest and does the searching. Either can drop out at any time: both keep recording,
/// and they exchange whole games when they meet again.
@MainActor
@Observable
final class GameSync {
    enum Role: String, Codable { case host, guest }

    struct Pairing: Codable, Equatable {
        let gameID: UUID
        let role: Role
        let code: String
    }

    enum Status: Equatable {
        case off
        /// Host: ready, nobody connected.
        case waiting
        /// Guest: looking for the host.
        case searching
        case connecting
        /// Connected to a phone that is tracking this team.
        case connected(Side)
        case failed(String)
    }

    private(set) var pairing: Pairing?
    private(set) var status: Status = .off
    /// Games other phones are sharing. Filled only while something is looking.
    private(set) var nearby: [NearbyGame] = []
    private(set) var searchProblem: String?

    @ObservationIgnored var localGame: (UUID) -> Game? = { _ in nil }
    @ObservationIgnored var trackedSide: (UUID) -> Side = { _ in .us }
    @ObservationIgnored var onGame: (Game) -> Void = { _ in }
    @ObservationIgnored var onPatch: (GamePatch) -> Void = { _ in }

    @ObservationIgnored private let deviceID: UUID
    @ObservationIgnored private let settings: LocalSettings
    @ObservationIgnored private var listener: PeerListener?
    @ObservationIgnored private var browser: PeerBrowser?
    @ObservationIgnored private var isListingGames = false
    /// The connection in use.
    @ObservationIgnored private var link: PeerLink?
    @ObservationIgnored private var peerID: UUID?
    /// Host: phones that have connected but not said hello yet.
    @ObservationIgnored private var pending: [PeerLink] = []
    @ObservationIgnored private var isAsleep = false
    @ObservationIgnored private var retry: Task<Void, Never>?

    init(deviceID: UUID, settings: LocalSettings) {
        self.deviceID = deviceID
        self.settings = settings
    }

    var isConnected: Bool {
        if case .connected = status { return true }
        return false
    }

    /// The team the other phone is tracking in this game, while connected.
    func peerSide(in gameID: UUID) -> Side? {
        guard pairing?.gameID == gameID, case .connected(let side) = status else { return nil }
        return side
    }

    // MARK: Starting and stopping

    func host(_ gameID: UUID) {
        let saved = settings.pairing(for: gameID)
        let code = saved?.role == .host ? saved?.code : nil
        let pairing = Pairing(gameID: gameID, role: .host, code: code ?? PeerSecurity.newCode())
        settings.setPairing(pairing, for: gameID)
        begin(pairing)
    }

    /// Remembered only once the host has let us in.
    func join(_ game: NearbyGame, code: String) {
        begin(Pairing(gameID: game.id, role: .guest, code: code))
    }

    /// Picks up where this game left off, if it was ever shared.
    func resume(_ gameID: UUID) {
        guard let saved = settings.pairing(for: gameID), saved != pairing else { return }
        begin(saved)
    }

    /// Ends sharing for good. The game stays on both phones.
    func stop() {
        if let pairing { settings.setPairing(nil, for: pairing.gameID) }
        end()
    }

    /// After a failure, once the user has fixed whatever it was.
    func tryAgain() {
        disconnect()
        connect()
    }

    /// Abandons a join that has not worked.
    func cancelJoin() {
        if !isConnected { end() }
    }

    func sleep() {
        isAsleep = true
        disconnect()
        updateBrowser()
    }

    func wake() {
        guard isAsleep else { return }
        isAsleep = false
        updateBrowser()
        if pairing != nil { connect() }
    }

    private func begin(_ pairing: Pairing) {
        disconnect()
        self.pairing = pairing
        connect()
    }

    private func end() {
        disconnect()
        pairing = nil
        status = .off
        updateBrowser()
    }

    private func disconnect() {
        retry?.cancel()
        retry = nil
        listener?.stop()
        listener = nil
        let links = pending + [link].compactMap { $0 }
        pending = []
        link = nil
        peerID = nil
        links.forEach { $0.close() }
    }

    private func connect() {
        guard let pairing, !isAsleep else { return }
        switch pairing.role {
        case .host:
            startListening(pairing)
        case .guest:
            status = .searching
            updateBrowser()
            connectToHost()
        }
    }

    private func fail(_ message: String) {
        disconnect()
        status = .failed(message)
        updateBrowser()
    }

    /// Tries again shortly, unless something else has happened by then.
    private func retrySoon() {
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.connect()
        }
    }

    // MARK: Sending

    func send(_ patch: GamePatch) {
        guard pairing?.gameID == patch.gameID, isConnected else { return }
        link?.send(.patch(patch))
    }

    func trackedSideChanged() {
        guard isConnected, let pairing else { return }
        link?.send(hello(pairing))
    }

    private func hello(_ pairing: Pairing) -> PeerMessage {
        .hello(PeerHello(deviceID: deviceID, side: trackedSide(pairing.gameID)))
    }

    private func sendGame(_ pairing: Pairing, to link: PeerLink) {
        if let game = localGame(pairing.gameID) { link.send(.snapshot(game)) }
    }

    // MARK: Host

    private func startListening(_ pairing: Pairing) {
        guard let game = localGame(pairing.gameID) else { return end() }
        do {
            let listener = try PeerListener(gameID: pairing.gameID, title: game.title, code: pairing.code)
            listener.onLink = { [weak self] link in self?.accept(link) }
            listener.onFailure = { [weak self] _ in self?.fail(GameSync.networkHelp) }
            listener.start()
            self.listener = listener
            status = .waiting
        } catch {
            fail(GameSync.networkHelp)
        }
    }

    private func accept(_ link: PeerLink) {
        pending.append(link)
        link.onMessage = { [weak self, weak link] message in
            guard let self, let link else { return }
            self.hostReceived(message, from: link)
        }
        link.onClose = { [weak self, weak link] _ in
            guard let self, let link else { return }
            self.pending.removeAll { $0 === link }
            if self.link === link {
                self.link = nil
                self.peerID = nil
                self.status = .waiting
            }
        }
        link.start()
    }

    private func hostReceived(_ message: PeerMessage, from link: PeerLink) {
        guard let pairing else { return }
        if self.link === link { return received(message) }

        // The first message from a new phone has to be a hello.
        guard case .hello(let hello) = message else { return link.close() }
        // Reading our version tells the guest's user to update, and it hangs up.
        guard hello.version == PeerHello.currentVersion else { return link.send(self.hello(pairing)) }
        if self.link != nil, peerID != hello.deviceID {
            // The guest hangs up when it reads this.
            return link.send(.busy)
        }
        // The same phone again means its old connection is dead, even if we have not noticed yet.
        let old = self.link
        pending.removeAll { $0 === link }
        self.link = link
        peerID = hello.deviceID
        old?.close()
        status = .connected(hello.side)
        link.send(self.hello(pairing))
        sendGame(pairing, to: link)
    }

    // MARK: Guest

    private func connectToHost() {
        guard let pairing, pairing.role == .guest, link == nil,
              let host = nearby.first(where: { $0.id == pairing.gameID })
        else { return }

        status = .connecting
        let link = PeerLink(to: host.endpoint, code: pairing.code)
        self.link = link
        link.onReady = { [weak self, weak link] in
            guard let self, let link else { return }
            link.send(self.hello(pairing))
            self.sendGame(pairing, to: link)
        }
        link.onMessage = { [weak self] message in self?.received(message) }
        link.onClose = { [weak self, weak link] reason in
            guard let self, self.link === link else { return }
            self.link = nil
            if reason == .wrongCode {
                self.fail("That code does not match. Check it on the other phone.")
            } else {
                self.status = .searching
                self.updateBrowser()
                self.retrySoon()
            }
        }
        link.start()
    }

    // MARK: Both

    private func received(_ message: PeerMessage) {
        guard let pairing else { return }
        switch message {
        case .hello(let hello):
            guard hello.version == PeerHello.currentVersion else {
                return fail("The two phones have different versions of the app. Update both.")
            }
            status = .connected(hello.side)
            updateBrowser()
        case .snapshot(let game):
            guard game.id == pairing.gameID else { return }
            if pairing.role == .guest { settings.setPairing(pairing, for: pairing.gameID) }
            onGame(game)
        case .patch(let patch):
            guard patch.gameID == pairing.gameID else { return }
            onPatch(patch)
        case .busy:
            fail("Another phone is already the second tracker for this game.")
        }
    }

    // MARK: Looking for games

    /// The Join screen calls this while it is open.
    func listGames(_ isListing: Bool) {
        isListingGames = isListing
        updateBrowser()
    }

    private func updateBrowser() {
        let isGuestLooking = pairing?.role == .guest && (status == .searching || status == .connecting)
        guard (isListingGames || isGuestLooking) && !isAsleep else {
            browser?.stop()
            browser = nil
            nearby = []
            return
        }
        guard browser == nil else { return }
        searchProblem = nil
        let browser = PeerBrowser()
        browser.onChange = { [weak self] games in
            guard let self else { return }
            // Our own shared game shows up too.
            self.nearby = games.filter { $0.id != self.pairing?.gameID || self.pairing?.role == .guest }
            self.connectToHost()
        }
        browser.onFailure = { [weak self] _ in self?.searchProblem = GameSync.networkHelp }
        browser.start()
        self.browser = browser
    }

    private static let networkHelp = """
        The phones can't reach each other. Turn on Wi-Fi, and allow Courtside under \
        Settings > Privacy & Security > Local Network.
        """
}
