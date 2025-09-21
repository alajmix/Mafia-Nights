import Foundation

// MARK: - Core game types

enum Alignment: String, Codable { case town, mafia, neutral }

enum Role: String, CaseIterable, Codable, Identifiable {
    case civilian, mafia, detective, doctor, grandma, cupid, moderator
    case mayor, bodyguard, vigilante, tracker, oracle
    case consigliere, framer, silencer, janitor
    case jester, arsonist, serialKiller, survivor, cultist

    var id: String { rawValue }

    var alignment: Alignment {
        switch self {
        case .mafia, .consigliere, .framer, .silencer, .janitor: return .mafia
        case .jester, .arsonist, .serialKiller, .survivor, .cultist, .moderator: return .neutral
        default: return .town
        }
    }

    var displayName: String {
        switch self {
        case .serialKiller: return "Serial Killer"
        default: return rawValue.capitalized
        }
    }
}

enum Phase: String, Codable { case lobby, night, day }

struct Player: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var role: Role? = nil
    var alive: Bool = true
}

struct Room: Identifiable, Codable, Hashable {
    var id = UUID()
    var code: String
    var hostName: String
    var players: [Player] = []
    var timerSeconds: Int = 15
    var phase: Phase = .lobby
    var started = false
}

// Host’s controls for how many of each role
struct RoleConfig: Codable, Equatable {
    var mafia = 2
    var detective = 1
    var doctor = 1
    var grandma = 0
    var cupid = 0
    var vigilante = 0
    var moderator = 0  // new
}

// MARK: - App state shared with SwiftUI

final class AppState: ObservableObject {
    // CURRENT PLAYER NAME (used to find your role, mafia chat, etc.)
    @Published var myName: String = ""

    enum Route: Hashable, Identifiable {
        case landing, host, join, lobby(Room), night(Room), day(Room)
        var id: String {
            switch self {
            case .landing: return "landing"
            case .host: return "host"
            case .join: return "join"
            case .lobby(let r): return "lobby_\(r.code)"
            case .night(let r): return "night_\(r.code)"
            case .day(let r): return "day_\(r.code)"
            }
        }
    }
    @Published var route: Route = .landing
}

// MARK: - Role assignment

func assignRoles(players: [Player], config: RoleConfig) -> [UUID: Role] {
    var bag: [Role] = []
    bag += Array(repeating: .mafia, count: max(0, config.mafia))
    bag += Array(repeating: .detective, count: max(0, config.detective))
    bag += Array(repeating: .doctor, count: max(0, config.doctor))
    bag += Array(repeating: .grandma, count: max(0, config.grandma))
    bag += Array(repeating: .cupid, count: max(0, config.cupid))
    bag += Array(repeating: .vigilante, count: max(0, config.vigilante))
    bag += Array(repeating: .moderator, count: max(0, config.moderator))

    // Fill remaining slots with civilians
    if players.count > bag.count {
        bag += Array(repeating: .civilian, count: players.count - bag.count)
    } else {
        bag = Array(bag.prefix(players.count))
    }

    var shuffled = bag.shuffled()
    var map: [UUID: Role] = [:]
    for p in players {
        map[p.id] = shuffled.removeFirst()
    }
    return map
}

// MARK: - Win condition

/// Returns "mafia", "town", or nil if the game should continue.
func winner(alive players: [Player]) -> String? {
    let alivePlayers = players.filter { $0.alive }
    let mafia = alivePlayers.filter { $0.role?.alignment == .mafia }.count
    let town  = alivePlayers.filter { $0.role?.alignment == .town }.count
    // moderator/neutral don't count for either side
    if mafia == 0 { return "town" }
    if mafia >= town { return "mafia" }   // parity: mafia wins when equal
    return nil
}
