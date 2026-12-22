# LANChat

A small macOS chat app for a home network. No server, no accounts, no third-party code.

- Shows who is on the network (green dot = online).
- One-to-one chats with history that survives restarts.
- A menu bar icon lists who is online and shows the number of unread messages.
- A message to someone offline is kept and sent when they come back. Your app must be running then.

## Requirements

- macOS 14 or later, Apple Silicon or Intel
- Xcode Command Line Tools (full Xcode is not needed):

```bash
xcode-select --install
```

## Install

```bash
git clone https://github.com/rsvlabs/LANChat.git
```

```bash
cd LANChat && sh install.sh
```

This builds the app, puts it in `/Applications` and opens it.
Do this on each Mac, and allow **Local Network** access if macOS asks.

Closing the window leaves the app running so messages still arrive; reopen it from the menu bar icon.
Quit with Cmd+Q or from the menu bar.

## Upgrade

From the cloned folder:

```bash
sh install.sh --update
```

This gets the latest source, builds it, quits the running app, replaces it and opens it again.
Chat history is kept. If the build fails, the installed app is left as it was.

Without `--update` the script installs the source as it is. Other options: `--no-open`, and
`INSTALL_DIR="$HOME/Applications"` if you cannot write to `/Applications`.

To build without installing, run `sh build.sh`.

### Copying the app instead of building it

`build.sh` also creates `build/LANChat.zip`. The app is not signed with an Apple Developer ID,
so a copied app is blocked the first time: open System Settings > Privacy & Security and choose
**Open Anyway**.

## Where history is kept

`~/Library/Application Support/LANChat/default/`: one JSON file per person in `history/`,
and this Mac's ID in `id`. Deleting the folder starts over with a new identity.

## Security

Use it only on a network you trust.

- Messages are encrypted in transit (X25519 key exchange, ChaChaPoly, new keys per message).
- There is **no authentication**: anyone on the network can run the app under any name, and an
  active attacker could sit in the middle.
- Your computer name is visible to others on the network.
- History on disk is **not** encrypted.

## Development

| File | Contents |
|---|---|
| `Sources/App.swift` | SwiftUI window |
| `Sources/Node.swift` | Bonjour discovery, sending and receiving |
| `Sources/Wire.swift` | Message format and encryption |
| `Sources/Store.swift` | History on disk |
| `tools/make-icon.swift` | Draws the app icon (`sh tools/make-icon.sh` to regenerate) |

Run the tests (two peers in one process):

```bash
sh test.sh
```

To try two copies on one Mac, after `sh build.sh`:

```bash
open -n build/LANChat.app && open -n --env LANCHAT_PROFILE=test build/LANChat.app
```

## If another Mac does not appear

- Both must be on the same network. Guest Wi-Fi often blocks devices from seeing each other.
- Check System Settings > Privacy & Security > Local Network.
- Try turning off a VPN.

## Contributing

Issues and pull requests are welcome. Please keep it small and free of third-party dependencies,
and run `sh test.sh` before sending a change.

## License

[MIT](LICENSE)
