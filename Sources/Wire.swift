import CryptoKit
import Foundation
import Network

// Every connection carries exactly one message:
//   sender -> public key, receiver -> public key, sender -> sealed Envelope, receiver -> sealed Ack
// Keys are new for each connection. This stops others on the network reading messages,
// but nobody's identity is checked.

struct Envelope: Codable {
    let id: UUID
    let from: UUID
    let fromName: String
    let to: UUID
    let text: String
    let date: Date
}

struct Ack: Codable {
    let id: UUID
}

enum Wire {
    static let maxFrame = 1_000_000

    static func key(_ mine: Curve25519.KeyAgreement.PrivateKey, theirs: Data,
                    senderKey: Data, receiverKey: Data) throws -> SymmetricKey {
        let publicKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: theirs)
        return try mine.sharedSecretFromKeyAgreement(with: publicKey).hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: senderKey + receiverKey,
            sharedInfo: Data("lanchat-v1".utf8), outputByteCount: 32)
    }

    static func seal<T: Encodable>(_ value: T, with key: SymmetricKey) throws -> Data {
        try ChaChaPoly.seal(JSONEncoder().encode(value), using: key).combined
    }

    static func open<T: Decodable>(_ type: T.Type, _ data: Data, with key: SymmetricKey) throws -> T {
        let plain = try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: data), using: key)
        return try JSONDecoder().decode(type, from: plain)
    }
}

extension NWConnection {
    /// Sends one length-prefixed frame.
    func sendFrame(_ data: Data, then: @escaping (Bool) -> Void) {
        var length = UInt32(data.count).bigEndian
        let frame = Data(bytes: &length, count: 4) + data
        send(content: frame, completion: .contentProcessed { then($0 == nil) })
    }

    /// Receives one length-prefixed frame, or nil on error or a bad length.
    func receiveFrame(_ then: @escaping (Data?) -> Void) {
        receive(minimumIncompleteLength: 4, maximumLength: 4) { header, _, _, _ in
            guard let header, header.count == 4 else { return then(nil) }
            let length = header.reduce(0) { $0 << 8 | Int($1) }
            guard length > 0, length <= Wire.maxFrame else { return then(nil) }
            self.receive(minimumIncompleteLength: length, maximumLength: length) { body, _, _, _ in
                then(body?.count == length ? body : nil)
            }
        }
    }
}
