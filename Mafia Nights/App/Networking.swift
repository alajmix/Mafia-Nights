import Foundation

// MARK: Server DTOs (exact wire format)
private struct SPlayer: Codable { let id: UUID; let name: String }
private struct SRoom: Codable {
    let id: UUID
    let code: String
    let players: [SPlayer]
    let started: Bool
}
private enum WSInbound: Codable {
    case room(SRoom)
    case system(String)
    case chat(String)
}

// MARK: - WebSocket client
final class WSClient: ObservableObject {
    @Published var room: Room?                                   // main room model for screens
    @Published var lastVote: (from: String, target: String)? = nil  // for Day tally
    @Published var lastSystem: String? = nil                     // raw system line (results/wins/ties/etc)
    @Published var banner: String? = nil                         // short UI banner text (optional)

    private let session = URLSession(configuration: .default)
    private var socket: URLSessionWebSocketTask?

    private var lastHostName: String = ""
    private var lastTimer: Int = 15

    func rememberTimer(_ seconds: Int) { lastTimer = seconds }

    // MARK: - Prewarm / retry helpers

    /// Hit the health endpoint to wake Render free instances (they spin down).
    private func prewarm(host: String, completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: "https://\(host)/health") else {
            completion(false); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 10
        URLSession.shared.dataTask(with: req) { _, resp, _ in
            if let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                completion(true)
            } else {
                completion(false)
            }
        }.resume()
    }

    /// Create a socket task and start listening. Retries with a tiny backoff when it fails.
    private func openSocket(to url: URL, retries: Int, onUpdate: @escaping (Room) -> Void) {
        let task = session.webSocketTask(with: url)
        self.socket = task
        task.resume()

        // Quick ping to verify the connection; retry on failure
        task.sendPing { [weak self] err in
            if let err {
                print("❌ WS ping on open error:", err.localizedDescription)
                task.cancel()
                if retries > 0 {
                    let delay = pow(2.0, Double(3 - retries))  // 1s, 2s, 4s
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        self?.openSocket(to: url, retries: retries - 1, onUpdate: onUpdate)
                    }
                }
                return
            }
            print("✅ WS ping OK")
            self?.listen(onUpdate: onUpdate)
        }
    }

    func connect(host: String, port: Int, code: String, name: String, onUpdate: @escaping (Room)->Void) {
        lastHostName = name

        var comps = URLComponents()
        comps.scheme = (port == 443) ? "wss" : "ws"
        comps.host   = host
        comps.port   = port
        comps.path   = "/ws"
        comps.queryItems = [
            .init(name: "room", value: code),
            .init(name: "name", value: name)
        ]

        guard let url = comps.url else { print("❌ BAD URL"); return }
        print("🌐 WS URL ->", url.absoluteString)

        // 1) Prewarm the Render instance (free tier may be cold)
        prewarm(host: host) { [weak self] _ in
            // 2) Open socket with a few retries
            DispatchQueue.main.async {
                self?.openSocket(to: url, retries: 3, onUpdate: onUpdate)
            }
        }
    }

    private func listen(onUpdate: @escaping (Room)->Void) {
        socket?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let e):
                print("❌ WS receive error:", e)
            case .success(let msg):
                switch msg {
                case .string(let s): self.handle(text: s, onUpdate: onUpdate)
                case .data(let d):   print("ℹ️ binary len=", d.count)
                @unknown default:    print("ℹ️ unknown message")
                }
            }
            self.listen(onUpdate: onUpdate)
        }
    }

    private func handle(text: String, onUpdate: @escaping (Room)->Void) {
        print("📩 WS message:", text)
        guard let data = text.data(using: .utf8) else { return }

        if let inbound = try? JSONDecoder().decode(WSInbound.self, from: data) {
            switch inbound {
            case .room(let sroom):
                DispatchQueue.main.async {
                    self.applyRoomSnapshot(sroom, onUpdate: onUpdate)
                }

            case .system(let msg):
                DispatchQueue.main.async {
                    self.handleSystem(msg, onUpdate: onUpdate)
                }

            case .chat(let s):
                print("💬 Chat:", s)
            }
        } else {
            print("⚠️ Could not decode as WSInbound")
        }
    }

    // MARK: - ROOM MERGE (use server IDs)
    private func applyRoomSnapshot(_ sroom: SRoom, onUpdate: @escaping (Room)->Void) {
        // Build players from server list; try to keep existing role/alive by name match
        let existing = room
        var mergedPlayers: [Player] = []
        for sp in sroom.players {
            if let old = existing?.players.first(where: { $0.name == sp.name }) {
                mergedPlayers.append(Player(id: sp.id, name: old.name, role: old.role, alive: old.alive))
            } else {
                mergedPlayers.append(Player(id: sp.id, name: sp.name))
            }
        }

        var mapped = Room(
            code: sroom.code,
            hostName: existing?.hostName.isEmpty == false ? existing!.hostName : lastHostName,
            players: mergedPlayers,
            timerSeconds: existing?.timerSeconds ?? lastTimer,
            phase: existing?.phase ?? .lobby,
            started: sroom.started
        )
        self.room = mapped
        onUpdate(mapped)
    }

    // MARK: - SYSTEM HANDLING (authoritative events from server)
    private func handleSystem(_ msg: String, onUpdate: @escaping (Room)->Void) {
        lastSystem = msg

        if msg.hasPrefix("phase:") {
            let p = msg.replacingOccurrences(of: "phase:", with: "")
            if var cur = room {
                cur.phase = (p == "day") ? .day : .night
                room = cur
                onUpdate(cur)
            }
            return
        }

        if msg.hasPrefix("vote:") {
            // format: vote:target:<uuid-or-skip>:from:<name>
            let parts = msg.split(separator: ":").map(String.init)
            if parts.count >= 5, parts[0] == "vote", parts[1] == "target", parts[3] == "from" {
                let target = parts[2]
                let from   = parts[4]
                lastVote = (from, target)
            }
            return
        }

        if msg.hasPrefix("day:lynched:") {
            let key = msg.replacingOccurrences(of: "day:lynched:", with: "")
            if let id = UUID(uuidString: key) { markDead(id) }
            banner = "Voted out: \(nameFor(idString: key))"
            return
        }

        if msg == "day:skip" {
            banner = "No one was eliminated."
            return
        }

        if msg.hasPrefix("day:tie:") {
            banner = "Tie — awaiting Mayor decision."
            return
        }

        if msg == "win:town" {
            banner = "Town wins!"
            return
        }
        if msg == "win:mafia" {
            banner = "Mafia wins!"
            return
        }

        if msg.hasPrefix("result:") {
            parseResultLine(String(msg.dropFirst("result:".count)))
            return
        }

        // Other system lines (joined/left, etc.)
        print("ℹ️ System:", msg)
    }

    // MARK: - Result line parsing
    private func parseResultLine(_ line: String) {
        // Known shapes:
        // detective:<uuid>:<role>:<alignment>
        // doctor:protect:<uuid>
        // mafia:kill:<uuid> / mafia:blocked:<uuid>
        // grandma:armed:<uuid> / grandma:trap_killed_mafia:<uuid> / grandma:killed:<uuid> / grandma:doubletargeted:<uuid>
        // cupid:linked:<targetUUID>:with:<cupidUUID> / cupid:died_with:<targetUUID>
        // vigilante:shot:<uuid> / vigilante:blocked:<uuid> / vigilante:too_early:<id>
        // doctor:selfheal_denied:<id>

        let parts = line.split(separator: ":").map(String.init)
        guard let head = parts.first else { return }

        switch head {
        case "detective":
            if parts.count >= 4,
               let uuid = UUID(uuidString: parts[1]) {
                let role = parts[2]
                let align = parts[3].capitalized
                banner = "Detective: \(nameFor(id: uuid)) is \(role.capitalized) (\(align))"
            }

        case "doctor":
            if parts.count >= 3 {
                let kind = parts[1]
                if kind == "protect", let uuid = UUID(uuidString: parts[2]) {
                    banner = "Doctor protected \(nameFor(id: uuid))"
                } else if kind == "selfheal_denied", parts.count >= 3 {
                    banner = "Doctor self-heal denied"
                }
            }

        case "mafia":
            if parts.count >= 3 {
                let kind = parts[1]
                if kind == "kill", let uuid = UUID(uuidString: parts[2]) {
                    markDead(uuid)
                    banner = "A body was found: \(nameFor(id: uuid))"
                } else if kind == "blocked", let uuid = UUID(uuidString: parts[2]) {
                    banner = "Mafia kill blocked on \(nameFor(id: uuid))"
                }
            }

        case "grandma":
            if parts.count >= 3 {
                let kind = parts[1]
                if kind == "armed", let uuid = UUID(uuidString: parts[2]) {
                    banner = "\(nameFor(id: uuid)) armed their trap"
                } else if kind == "trap_killed_mafia", let uuid = UUID(uuidString: parts[2]) {
                    markDead(uuid)
                    banner = "Grandma’s trap killed \(nameFor(id: uuid))"
                } else if kind == "killed", let uuid = UUID(uuidString: parts[2]) {
                    markDead(uuid)
                    banner = "Grandma was killed"
                } else if kind == "doubletargeted", let uuid = UUID(uuidString: parts[2]) {
                    banner = "Grandma was double-targeted and survived"
                }
            }

        case "cupid":
            if parts.count >= 3 {
                let kind = parts[1]
                if kind == "linked", parts.count >= 5 {
                    let t = parts[2]
                    banner = "Cupid linked \(nameFor(idString: t))"
                } else if kind == "died_with", let uuid = UUID(uuidString: parts[2]) {
                    // cupid died because partner died at night
                    banner = "Cupid died with \(nameFor(id: uuid))"
                }
            }

        case "vigilante":
            if parts.count >= 3 {
                let kind = parts[1]
                if kind == "shot", let uuid = UUID(uuidString: parts[2]) {
                    // Apply death only if not blocked; server already announced blocked separately
                    markDead(uuid)
                    banner = "A shot echoed… \(nameFor(id: uuid))"
                } else if kind == "blocked", let uuid = UUID(uuidString: parts[2]) {
                    banner = "Vigilante shot was blocked on \(nameFor(id: uuid))"
                } else if kind == "too_early" {
                    banner = "Vigilante unavailable Night 1"
                }
            }

        default:
            break
        }
    }

    // MARK: - Local room mutations
    private func nameFor(idString: String) -> String {
        if let id = UUID(uuidString: idString) { return nameFor(id: id) }
        if idString == "skip" { return "Skip" }
        return idString
    }

    private func nameFor(id: UUID) -> String {
        if let n = room?.players.first(where: { $0.id == id })?.name { return n }
        return id.uuidString
    }

    private func markDead(_ id: UUID) {
        guard var cur = room else { return }
        if let idx = cur.players.firstIndex(where: { $0.id == id }) {
            cur.players[idx].alive = false
            room = cur
        }
    }

    // MARK: sending helpers

    func start() { send("\"start\"") }  // server accepts quoted "start"

    func send(_ text: String) {
        socket?.send(.string(text)) { err in
            if let err { print("❌ WS send error:", err) }
            else { print("📤 Sent:", text) }
        }
    }

    /// Send any JSON dictionary (used for phase, votes, chat, actions)
    func sendJSON(_ dict: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: []),
              let s = String(data: data, encoding: .utf8) else {
            print("❌ JSON encode failed"); return
        }
        send(s)
    }

    func close() {
        print("🔌 WS closing")
        socket?.cancel()
    }
}
