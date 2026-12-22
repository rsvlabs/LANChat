import CryptoKit
import Foundation
import Network

/// This Mac on the network: announces itself, finds others, sends and receives.
/// Everything runs on the main queue.
final class Node {
    static let maxTextBytes = 100_000

    let id: UUID
    let name: String
    let store: Store
    /// People currently visible on the network.
    private(set) var online: [UUID: (name: String, endpoint: NWEndpoint)] = [:]

    var onChange: () -> Void = {}
    var onIncoming: (UUID) -> Void = { _ in }
    var onProblem: (String) -> Void = { _ in }

    private let type: String
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var retry: Timer?
    private var sending: Set<UUID> = []

    init(id: UUID, name: String, store: Store, type: String = "_lanchat._tcp") {
        self.id = id
        self.name = name
        self.store = store
        self.type = type
    }

    func start() throws {
        let listener = try NWListener(using: .tcp)
        listener.service = NWListener.Service(name: id.uuidString, type: type,
                                              txtRecord: NWTXTRecord(["name": name]))
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        listener.stateUpdateHandler = { [weak self] state in
            if case .failed(let error) = state { self?.onProblem("Cannot receive messages: \(error)") }
        }
        listener.start(queue: .main)
        self.listener = listener

        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: type, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in self?.found(results) }
        browser.stateUpdateHandler = { [weak self] state in
            switch state {
            case .waiting(let error), .failed(let error):
                self?.onProblem("Cannot search the network. Check System Settings > Privacy & Security > Local Network. (\(error))")
            default: break
            }
        }
        browser.start(queue: .main)
        self.browser = browser

        retry = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.flushAll() }
    }

    func stop() {
        retry?.invalidate()
        browser?.cancel()
        listener?.cancel()
    }

    /// Saves the message first, so it survives a restart and is sent when the other person is online.
    func send(_ text: String, to peer: UUID) throws {
        let message = Message(id: UUID(), text: text, date: Date(), outgoing: true, delivered: false)
        try store.update(peer, name: online[peer]?.name) { $0.messages.append(message) }
        onChange()
        flush(peer)
    }

    private func found(_ results: Set<NWBrowser.Result>) {
        var now: [UUID: (name: String, endpoint: NWEndpoint)] = [:]
        for result in results {
            guard case .service(let service, _, _, _) = result.endpoint,
                  let peer = UUID(uuidString: service), peer != id else { continue }
            var peerName = "Unknown"
            if case .bonjour(let record) = result.metadata, let value = record["name"] { peerName = value }
            now[peer] = (peerName, result.endpoint)
        }
        online = now
        onChange()
        flushAll()
    }

    private func flushAll() {
        online.keys.forEach(flush)
    }

    /// Sends the oldest undelivered message to a person, one at a time to keep the order.
    private func flush(_ peer: UUID) {
        guard !sending.contains(peer), let target = online[peer],
              let message = store.conversations[peer]?.messages.first(where: { $0.outgoing && !$0.delivered })
        else { return }
        sending.insert(peer)
        deliver(message, to: peer, at: target.endpoint) { [weak self] ok in
            guard let self else { return }
            self.sending.remove(peer)
            guard ok else { return } // The timer tries again.
            do {
                try self.store.update(peer) { conversation in
                    if let i = conversation.messages.firstIndex(where: { $0.id == message.id }) {
                        conversation.messages[i].delivered = true
                    }
                }
            } catch {
                return self.onProblem("Cannot save history: \(error.localizedDescription)")
            }
            self.onChange()
            self.flush(peer)
        }
    }

    private func deliver(_ message: Message, to peer: UUID, at endpoint: NWEndpoint,
                         done: @escaping (Bool) -> Void) {
        let connection = NWConnection(to: endpoint, using: .tcp)
        var finished = false
        let finish = { (ok: Bool) in
            guard !finished else { return }
            finished = true
            connection.cancel()
            done(ok)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { finish(false) }

        let mine = Curve25519.KeyAgreement.PrivateKey()
        let myKey = mine.publicKey.rawRepresentation
        let envelope = Envelope(id: message.id, from: id, fromName: name, to: peer,
                                text: message.text, date: message.date)

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                connection.sendFrame(myKey) { sent in
                    guard sent else { return finish(false) }
                    connection.receiveFrame { theirKey in
                        guard let theirKey,
                              let key = try? Wire.key(mine, theirs: theirKey, senderKey: myKey, receiverKey: theirKey),
                              let sealed = try? Wire.seal(envelope, with: key) else { return finish(false) }
                        connection.sendFrame(sealed) { sent in
                            guard sent else { return finish(false) }
                            connection.receiveFrame { reply in
                                let ack = reply.flatMap { try? Wire.open(Ack.self, $0, with: key) }
                                finish(ack?.id == message.id)
                            }
                        }
                    }
                }
            case .failed, .waiting:
                finish(false)
            default: break
            }
        }
        connection.start(queue: .main)
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { connection.cancel() }
        let mine = Curve25519.KeyAgreement.PrivateKey()
        let myKey = mine.publicKey.rawRepresentation

        connection.receiveFrame { [weak self] theirKey in
            guard let theirKey,
                  let key = try? Wire.key(mine, theirs: theirKey, senderKey: theirKey, receiverKey: myKey)
            else { return connection.cancel() }
            connection.sendFrame(myKey) { sent in
                guard sent else { return connection.cancel() }
                connection.receiveFrame { sealed in
                    guard let self, let sealed,
                          let envelope = try? Wire.open(Envelope.self, sealed, with: key),
                          envelope.to == self.id, self.receive(envelope),
                          let ack = try? Wire.seal(Ack(id: envelope.id), with: key)
                    else { return connection.cancel() }
                    connection.sendFrame(ack) { _ in connection.cancel() }
                }
            }
        }
    }

    /// Returns true once the message is safely on disk.
    private func receive(_ envelope: Envelope) -> Bool {
        // A resend after a lost ack must not show up twice.
        let known = store.conversations[envelope.from]?.messages
            .contains { $0.id == envelope.id && !$0.outgoing } ?? false
        if known { return true }
        do {
            try store.update(envelope.from, name: envelope.fromName) {
                $0.messages.append(Message(id: envelope.id, text: envelope.text, date: envelope.date,
                                           outgoing: false, delivered: true))
                $0.unread += 1
            }
        } catch {
            onProblem("Cannot save history: \(error.localizedDescription)")
            return false
        }
        onIncoming(envelope.from)
        onChange()
        return true
    }
}
