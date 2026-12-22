// Two peers in one process, talking over real Bonjour and TCP.
import Foundation

let root = FileManager.default.temporaryDirectory.appendingPathComponent("lanchat-test-\(UUID().uuidString)")
let type = "_lanchat-test._tcp" // Separate from the app, so a running app is not involved.
let aID = UUID(), bID = UUID()
var failures = 0

func check(_ ok: Bool, _ what: String) {
    print(ok ? "PASS  \(what)" : "FAIL  \(what)")
    if !ok { failures += 1 }
}

func wait(_ seconds: Double = 15, until done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while !done() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    return done()
}

func makeNode(_ id: UUID, _ name: String) throws -> Node {
    let node = Node(id: id, name: name, store: try Store(folder: root.appendingPathComponent(name)), type: type)
    node.onProblem = { print("problem (\(name)): \($0)") }
    try node.start()
    return node
}

func texts(_ node: Node, _ peer: UUID) -> [String] {
    node.store.conversations[peer]?.messages.map(\.text) ?? []
}

let a = try makeNode(aID, "Alice")
var b = try makeNode(bID, "Bob")

check(wait { a.online[bID]?.name == "Bob" && b.online[aID]?.name == "Alice" }, "both see each other online")

try a.send("hello", to: bID)
try a.send("second ✓ émoji 👋", to: bID)
check(wait { texts(b, aID) == ["hello", "second ✓ émoji 👋"] }, "messages arrive in order")
check(wait { a.store.conversations[bID]!.messages.allSatisfy(\.delivered) }, "sender sees them delivered")

try b.send("hi back", to: aID)
check(wait { texts(a, bID).last == "hi back" }, "reply arrives")

b.stop()
check(wait { a.online[bID] == nil }, "closed peer shows offline")
try a.send("while you were away", to: bID)
_ = wait(2) { false }
check(a.store.conversations[bID]!.messages.last!.delivered == false, "offline message stays pending")

b = try makeNode(bID, "Bob")
check(texts(b, aID).count == 3, "history survives a restart")
check(wait(25) { texts(b, aID).last == "while you were away" }, "pending message sent when peer returns")
check(wait { a.store.conversations[bID]!.messages.last!.delivered }, "and marked delivered")
check(texts(b, aID).count == 4, "no duplicates")

try? FileManager.default.removeItem(at: root)
print(failures == 0 ? "All tests passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
