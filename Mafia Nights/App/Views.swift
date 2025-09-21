


import SwiftUI
import AVFoundation

// MARK: - Tiny translation helper (English / Arabic)
private enum LangStore {
    static var current: String {
        // Read from UserDefaults written by @AppStorage("lang") elsewhere
        UserDefaults.standard.string(forKey: "lang") ?? "en"
    }
}
@inline(__always) func T(_ en: String, _ ar: String) -> String {
    LangStore.current == "ar" ? ar : en
}

// MARK: - Haptics helper (lightweight, safe if haptics not available)
func haptic(_ type: UINotificationFeedbackGenerator.FeedbackType) {
    UINotificationFeedbackGenerator().notificationOccurred(type)
}

// MARK: - Room code helper

enum RoomCode {
    static func make() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<6).map { _ in chars.randomElement()! })
    }
}

// MARK: - Visual polish components

/// Soft mist overlay used on Night
struct NightOverlay: View {
    @State private var opacity = 0.0
    var body: some View {
        LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0.35), .clear],
                       startPoint: .top,
                       endPoint: .bottom)
            .ignoresSafeArea()
            .blur(radius: 10)
            .opacity(opacity)
            .onAppear {
                withAnimation(.easeInOut(duration: 1.2)) { opacity = 1 }
            }
    }
}

/// Tiny confetti for wins (no external packages)
struct Confetti: View {
    @State private var drop: CGFloat = -220
    var body: some View {
        ZStack {
            ForEach(0..<40, id: \.self) { i in
                Circle()
                    .frame(width: 6, height: 6)
                    .offset(x: CGFloat(Int.random(in: -160...160)), y: drop)
                    .rotationEffect(.degrees(Double.random(in: 0...360)))
                    .opacity(0.9)
                    .animation(.interpolatingSpring(stiffness: 45, damping: 10).delay(Double(i) * 0.02), value: drop)
            }
        }
        .allowsHitTesting(false)
        .onAppear { drop = 640 }
    }
}

/// Tiny phase toast that slides from top and auto-hides
struct PhaseToast: View {
    let title: String
    @State private var offsetY: CGFloat = -50
    var body: some View {
        Text(title)
            .font(.headline)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.4), radius: 8, x: 0, y: 6)
            .offset(y: offsetY)
            .onAppear {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                    offsetY = 0
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        offsetY = -50
                    }
                }
            }
    }
}

/// Simple QR generator (for invites)
struct QRCodeView: View {
    let text: String
    var body: some View {
        if let img = generateQR(text) {
            Image(uiImage: img)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 220, maxHeight: 220)
                .background(.white)
                .cornerRadius(12)
                .padding(8)
        } else {
            Text("QR unavailable").foregroundColor(.white.opacity(0.7))
        }
    }
    private func generateQR(_ string: String) -> UIImage? {
        let data = string.data(using: .utf8)
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let context = CIContext()
        if let cg = context.createCGImage(scaled, from: scaled.extent) {
            return UIImage(cgImage: cg)
        }
        return nil
    }
}

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var app: AppState
    @StateObject private var ws = WSClient()

    // ⬇️ Set to YOUR Render host (no https://)
    @State private var host = "mafia-nights-server.onrender.com"
    @State private var port = 443

    @AppStorage("lang") private var lang: String = "en"

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black, Color(red:0.05, green:0.07, blue:0.12)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()

            switch app.route {
            case .landing:
                LandingView(app: app)

            case .host:
                HostView(app: app, ws: ws, host: host, port: port)

            case .join:
                JoinView(app: app, ws: ws, host: host, port: port)

            case .lobby(let r):
                LobbyView(room: r, ws: ws) { started in
                    app.route = .night(started)
                }
                .environmentObject(app)

            case .night(let r):
                NightView(room: r, ws: ws) { next in
                    app.route = .day(next)
                }
                .environmentObject(app)

            case .day(let r):
                DayView(room: r, ws: ws) { next in
                    app.route = .night(next)
                }
                .environmentObject(app)
            }
        }
        .environment(\.layoutDirection, lang == "ar" ? .rightToLeft : .leftToRight)
        .preferredColorScheme(.dark)
        .animation(.easeInOut, value: app.route.id)
    }
}

// MARK: - Landing

struct LandingView: View {
    let app: AppState
    @AppStorage("lang") private var lang: String = "en"
    var body: some View {
        VStack(spacing:18){
            Image(systemName:"moon.stars.fill").font(.system(size:64)).foregroundStyle(.orange)
            Text(T("Mafia Nights","ليالي المافيا")).font(.system(size:34, weight:.bold)).foregroundStyle(.white)
            Text(T("Host or join a room","استضف أو انضم إلى غرفة")).foregroundStyle(.white.opacity(0.7))

            Picker("Language", selection: $lang) {
                Text("English").tag("en")
                Text("العربية").tag("ar")
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 280)

            HStack{
                Button(T("Create Room","إنشاء غرفة")) { app.route = .host }
                    .buttonStyle(.borderedProminent).tint(.red)
                Button(T("Join with Code","انضم برمز")) { app.route = .join }
                    .buttonStyle(.bordered).tint(.white)
            }
        }
        .padding()
    }
}

// MARK: - Host

struct HostView: View {
    let app: AppState
    let ws: WSClient
    let host: String
    let port: Int

    @State private var name = "Host"
    @State private var code = RoomCode.make()
    @State private var timer = 15

    @State private var showURL = false
    @State private var lastURL = ""

    var body: some View {
        VStack(spacing: 16) {
            Text(T("Create Room","إنشاء غرفة")).font(.largeTitle.bold()).foregroundStyle(.white)

            VStack(alignment: .leading, spacing: 8) {
                TextField(T("Your name","اسمك"), text: $name)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Text(T("Room Code","رمز الغرفة"))
                    Spacer()
                    Text(code).monospaced().bold()
                }
                Stepper("\(T("Night Timer:","مؤقت الليل:")) \(timer)s", value: $timer, in: 10...60, step: 5)
            }
            .padding(12)
            .background(.white.opacity(0.06))
            .cornerRadius(12)

            Button(T("Open Lobby","افتح الردهة")) {
                let myName = name.isEmpty ? "Host" : name
                app.myName = myName
                let roomCode = code

                // Show the exact WS URL once
                var c = URLComponents()
                c.scheme = (port == 443) ? "wss" : "ws"
                c.host = host; c.port = port; c.path = "/ws"
                c.queryItems = [.init(name: "room", value: roomCode),
                                .init(name: "name", value: myName)]
                lastURL = c.url?.absoluteString ?? "bad url"
                showURL = true

                // Move into lobby locally
                let temp = Room(code: roomCode, hostName: myName,
                                players: [Player(name: myName)],
                                timerSeconds: timer, phase: .lobby, started: false)
                app.route = .lobby(temp)

                // Remember timer and connect; only update Lobby if we are still on Lobby
                ws.rememberTimer(timer)
                ws.connect(host: host, port: port, code: roomCode, name: myName) { room in
                    DispatchQueue.main.async {
                        if case .lobby = app.route {
                            app.route = .lobby(room)
                        }
                    }
                }
            }
            .buttonStyle(.borderedProminent).tint(.red)
        }
        .padding()
        .alert(T("Connecting…","جارٍ الاتصال…"), isPresented: $showURL) { Button("OK", role: .cancel) {} } message: { Text(lastURL) }
    }
}

// MARK: - Join

struct JoinView: View {
    let app: AppState
    let ws: WSClient
    let host: String
    let port: Int

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var code = ""
    @State private var showScanner = false

    var body: some View {
        VStack(spacing:16){
            HStack {
                Button(T("Back","رجوع")) { dismiss(); app.route = .landing }
                    .buttonStyle(.bordered)
                Spacer()
            }
            Text(T("Join Room","انضم إلى غرفة")).font(.largeTitle.bold()).foregroundStyle(.white)

            VStack(alignment:.leading, spacing:8){
                TextField(T("Your name","اسمك"), text:$name).textFieldStyle(.roundedBorder)
                TextField(T("6-letter code","رمز من 6 أحرف"), text:$code)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.characters)
            }
            .padding(12)
            .background(.white.opacity(0.06))
            .cornerRadius(12)

            Button(T("Join","انضم")) {
                let myName = name.isEmpty ? "Player" : name
                app.myName = myName
                let roomCode = code.uppercased()

                ws.connect(host: host, port: port, code: roomCode, name: myName) { room in
                    DispatchQueue.main.async {
                        if case .lobby = app.route {
                            app.route = .lobby(room)
                        }
                    }
                }
            }
            .buttonStyle(.borderedProminent).tint(.red)

            Button(T("Scan QR","مسح رمز QR")) { showScanner = true }
                .buttonStyle(.bordered)
        }
        .padding()
        .sheet(isPresented: $showScanner) {
            QRScannerSheet { value in
                // Accept either full wss URL or raw 6-letter code
                if value.hasPrefix("ws") || value.hasPrefix("wss") {
                    if let comps = URLComponents(string: value),
                       let room = comps.queryItems?.first(where: { $0.name == "room" })?.value {
                        code = room.uppercased()
                    }
                } else {
                    code = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                }
                showScanner = false
            }
        }
    }
}

// MARK: - QR Scanner (AVFoundation)
struct QRScannerSheet: UIViewControllerRepresentable {
    var onFound: (String)->Void
    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()
        let session = AVCaptureSession()
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else { return vc }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        session.addOutput(output)
        output.setMetadataObjectsDelegate(context.coordinator, queue: .main)
        output.metadataObjectTypes = [.qr]
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = UIScreen.main.bounds
        vc.view.layer.addSublayer(preview)
        context.coordinator.session = session
        session.startRunning()
        return vc
    }
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }
    class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        var onFound: (String)->Void
        var session: AVCaptureSession?
        init(onFound: @escaping (String)->Void) { self.onFound = onFound }
        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let s = obj.stringValue else { return }
            session?.stopRunning()
            onFound(s)
        }
    }
}

// MARK: - Lobby helpers

private struct PlayerRow: View {
    let p: Player
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.white.opacity(0.15))
                    .frame(width: 28, height: 28)
                Text(String(p.name.prefix(1)))
                    .font(.callout.bold())
                    .foregroundColor(.white)
            }
            Text(p.name).foregroundColor(.white)
            Spacer()
            if let r = p.role {
                Text(r.displayName)
                    .italic()
                    .foregroundColor(.white.opacity(0.7))
            }
        }
        .padding(.vertical, 3)
    }
}

private struct StepperRow: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var body: some View { Stepper("\(label): \(value)", value: $value, in: range) }
}

// MARK: - Lobby

struct LobbyView: View {
    @EnvironmentObject var app: AppState
    var room: Room
    let ws: WSClient
    let onStart: (Room) -> Void

    @State private var local: Room
    @State private var roleConfig = RoleConfig()
    @State private var showInviteQR = false

    init(room: Room, ws: WSClient, onStart: @escaping (Room)->Void) {
        self.room = room; self.ws = ws; self.onStart = onStart
        _local = State(initialValue: room)
        _roleConfig = State(initialValue: {
            var r = RoleConfig()
            r.mafia = 1
            r.vigilante = 2
            return r
        }())
    }

    private var header: some View {
        HStack {
            Text("\(T("Lobby","الردهة")) · \(T("Code","الرمز")): \(local.code)")
                .font(.title2.bold())
                .foregroundColor(.white)
            Spacer()
        }
    }

    private var playersBox: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(local.players) { p in PlayerRow(p: p) }
        }
        .padding(12)
        .background(.white.opacity(0.06))
        .cornerRadius(12)
    }

    private var roleControls: some View {
        let mafiaMax = max(1, local.players.count / 2)
        return VStack(alignment: .leading, spacing: 8) {
            StepperRow(label: "Mafia",     value: $roleConfig.mafia,     range: 1...mafiaMax)
            StepperRow(label: "Detective", value: $roleConfig.detective, range: 0...2)
            StepperRow(label: "Doctor",    value: $roleConfig.doctor,    range: 0...2)
            StepperRow(label: "Grandma",   value: $roleConfig.grandma,   range: 0...1)
            StepperRow(label: "Cupid",     value: $roleConfig.cupid,     range: 0...1)
            StepperRow(label: "Vigilante", value: $roleConfig.vigilante, range: 0...6)
            StepperRow(label: "Moderator", value: $roleConfig.moderator, range: 0...1)
        }
        .padding(12)
        .background(.white.opacity(0.06))
        .cornerRadius(12)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            playersBox
            roleControls

            Button {
                showInviteQR = true
            } label: {
                Label(T("Show Invite QR","عرض رمز الدعوة"), systemImage: "qrcode")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(.white)
            .foregroundStyle(.white)

            Button(T("Assign Roles & Start","تعيين الأدوار وبدء اللعب")) {
                // 1) assign
                let map = assignRoles(players: local.players, config: roleConfig)

                // 2) apply locally
                var updated = local
                updated.players = updated.players.map { p in
                    var q = p; q.role = map[p.id]; return q
                }
                updated.started = true
                updated.phase = .night

                // 3) notify server (string-keyed)
                let stringMap: [String:String] =
                    Dictionary(uniqueKeysWithValues: map.map { ($0.key.uuidString, $0.value.rawValue) })
                ws.sendJSON([
                    "type": "assign",
                    "roles": stringMap,
                    "phase": "night",
                    "code": updated.code
                ])

                // 4) advance immediately
                app.route = .night(updated)
                onStart(updated)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .padding()
        .onReceive(ws.$room) { r in
            if let r {
                local = r
                if r.started && r.phase == .night { app.route = .night(r) }
                if r.started && r.phase == .day   { app.route = .day(r) }
            }
        }
        .sheet(isPresented: $showInviteQR) {
            VStack(spacing: 16) {
                Text(T("Scan to Join","امسح للانضمام")).font(.title2.bold())
                // Use wss with your server domain; port 443 implied
                let invite = "wss://mafia-nights-server.onrender.com/ws?room=\(local.code)"
                QRCodeView(text: invite)
                Text(invite).font(.footnote).multilineTextAlignment(.center).opacity(0.7)
                Button(T("Close","إغلاق")) { showInviteQR = false }
                    .buttonStyle(.borderedProminent).tint(.red)
            }
            .padding()
            .presentationDetents([.medium])
        }
    }
}

// MARK: - Night (sequenced steps + mafia vote)
struct NightView: View {
    @EnvironmentObject var app: AppState
    var room: Room
    let ws: WSClient
    let onEnd: (Room)->Void

    // Night sub-steps in order
    enum NightStep: String, CaseIterable, Hashable {
        case mafia, detective, doctor, grandma, cupid, vigilante, complete
        var title: String {
            switch self {
            case .mafia: return "Mafia Vote"
            case .detective: return "Detective"
            case .doctor: return "Doctor"
            case .grandma: return "Grandma"
            case .cupid: return "Cupid"
            case .vigilante: return "Vigilante"
            case .complete: return "Resolving…"
            }
        }
    }

    // Timer + reveal
    @State private var t = 15
    @State private var showRole = true
    @State private var tickScale: CGFloat = 1.0

    // Ability state
    @State private var selectedTarget: UUID? = nil
    @State private var submittedSteps: Set<NightStep> = []
    @State private var cupidUsed = false
    @State private var vigilanteShots = 1
    @State private var nightIndex: Int = 1          // local gate for vigilante (server will also enforce)

    // Spectator
    @State private var spectate = false

    // Step management
    @State private var steps: [NightStep] = []
    @State private var stepIndex = 0
    private var currentStep: NightStep { steps.isEmpty ? .mafia : steps[min(stepIndex, steps.count-1)] }

    private var myPlayer: Player? {
        room.players.first(where: { $0.name == app.myName })
    }
    private var myRole: Role? { myPlayer?.role }
    private var iAmAlive: Bool { myPlayer?.alive ?? true }

    private var isMafia: Bool { myRole?.alignment == .mafia }
    private var isModerator: Bool { myRole == .moderator }
    private var isHost: Bool { app.myName == room.hostName }

    private var alivePlayers: [Player] { room.players.filter { $0.alive } }
    private var aliveOthers: [Player] { alivePlayers.filter { $0.id != myPlayer?.id } }
    private var hasRole: (Role) -> Bool { { r in room.players.contains { $0.role == r && $0.alive } } }

    // POST helper to your Render server for authoritative resolution
    private func postJSON(path: String, payload: [String: Any]) {
        guard let url = URL(string: "https://mafia-nights-server.onrender.com\(path)"),
              let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        URLSession.shared.dataTask(with: req) { _, _, err in
            if let err { print("POST \(path) error:", err.localizedDescription) }
        }.resume()
    }

    // --- Moderator panel ---
    private var moderatorPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Moderator Panel").font(.headline)
            ForEach(room.players) { p in
                HStack {
                    Text(p.name).bold()
                    Spacer()
                    Text(p.alive ? "Alive" : "Dead").opacity(0.7)
                    if let r = p.role {
                        Text("· \(r.displayName)").opacity(0.8)
                    }
                }
            }
        }
        .padding(10)
        .background(.white.opacity(0.06))
        .cornerRadius(10)
    }

    // --- Send helpers ---
    private func sendAction(role: String, op: String, target: UUID?) {
        var payload: [String: Any] = [
            "type": "action",
            "role": role,
            "op": op,
            "code": room.code,
            "from": app.myName
        ]
        if let target { payload["target"] = target.uuidString }
        ws.sendJSON(payload)
    }

    private func sendMafiaVote() {
        submittedSteps.insert(.mafia)
        if let tid = selectedTarget {
            sendAction(role: "mafia", op: "vote", target: tid)
        } else {
            sendAction(role: "mafia", op: "skip", target: nil)
        }
        haptic(.success)
    }

    private func nextStep() {
        guard stepIndex < steps.count-1 else {
            // final → resolve and advance to Day
            resolveAndAdvanceToDay()
            return
        }
        stepIndex += 1
        selectedTarget = nil
        // reset timer for next step
        t = room.timerSeconds
    }

    private func resolveAndAdvanceToDay() {
        var next = room
        next.phase = .day
        onEnd(next)
        // Ask server to resolve night authoritatively (deaths, results, phase:day)
        postJSON(path: "/resolve_night", payload: ["code": room.code])
        ws.sendJSON(["phase":"day","code": room.code]) // keep legacy clients in sync
        haptic(.success)
        nightIndex += 1
    }

    // --- Ability cards ---
    @ViewBuilder
    private func TargetPicker(title: String,
                              hint: String,
                              players: [Player],
                              selection: Binding<UUID?>,
                              allowSkip: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Text(hint).font(.footnote).opacity(0.7)
            ForEach(players) { p in
                Button {
                    selection.wrappedValue = p.id
                } label: {
                    HStack {
                        Image(systemName: selection.wrappedValue == p.id ? "largecircle.fill.circle" : "circle")
                        Text(p.name)
                        Spacer()
                    }
                }
                .buttonStyle(.plain)
            }
            if allowSkip {
                Button {
                    selection.wrappedValue = nil
                } label: {
                    HStack {
                        Image(systemName: selection.wrappedValue == nil ? "largecircle.fill.circle" : "circle")
                        Text("Skip")
                        Spacer()
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding()
        .background(.white.opacity(0.06))
        .cornerRadius(12)
    }

    @ViewBuilder
    private var mafiaCard: some View {
        if isMafia {
            TargetPicker(
                title: "Mafia: Night Kill Vote",
                hint: "Choose a target (majority will be resolved by server).",
                players: aliveOthers,
                selection: $selectedTarget,
                allowSkip: true
            )
            HStack {
                Button(submittedSteps.contains(.mafia) ? "Submitted" : "Submit Vote") {
                    guard !submittedSteps.contains(.mafia) else { return }
                    sendMafiaVote()
                }
                .buttonStyle(.borderedProminent).tint(.red)
                .disabled(submittedSteps.contains(.mafia))
                Spacer()
            }
        } else {
            Text("Mafia are choosing…")
                .padding(8)
                .background(.white.opacity(0.06))
                .cornerRadius(10)
        }
    }

    @ViewBuilder
    private var detectiveCard: some View {
        TargetPicker(
            title: "Detective: Inspect",
            hint: "Choose one player to learn their alignment.",
            players: aliveOthers,
            selection: $selectedTarget,
            allowSkip: true
        )
        HStack {
            Button(submittedSteps.contains(.detective) ? "Submitted" : "Inspect") {
                guard !submittedSteps.contains(.detective) else { return }
                submittedSteps.insert(.detective)
                if let tid = selectedTarget {
                    sendAction(role: "detective", op: "inspect", target: tid)
                } else {
                    sendAction(role: "detective", op: "skip", target: nil)
                }
                haptic(.success)
            }
            .buttonStyle(.borderedProminent).tint(.red)
            .disabled(submittedSteps.contains(.detective))
            Spacer()
        }
    }

    @ViewBuilder
    private var doctorCard: some View {
        TargetPicker(
            title: "Doctor: Protect",
            hint: "Choose one player to protect (including yourself).",
            players: alivePlayers,
            selection: $selectedTarget,
            allowSkip: true
        )
        HStack {
            Button(submittedSteps.contains(.doctor) ? "Submitted" : "Protect") {
                guard !submittedSteps.contains(.doctor) else { return }
                submittedSteps.insert(.doctor)
                if let tid = selectedTarget {
                    sendAction(role: "doctor", op: "protect", target: tid)
                } else {
                    sendAction(role: "doctor", op: "skip", target: nil)
                }
                haptic(.success)
            }
            .buttonStyle(.borderedProminent).tint(.red)
            .disabled(submittedSteps.contains(.doctor))
            Spacer()
        }
    }

    @ViewBuilder
    private var grandmaCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Grandma: Arm Trap").font(.headline)
            Text("Arm your door. Attackers die unless Mafia double-targets or only one Mafia remains.")
                .font(.footnote).opacity(0.7)
            HStack {
                Button(submittedSteps.contains(.grandma) ? "Armed" : "Arm for tonight") {
                    guard !submittedSteps.contains(.grandma) else { return }
                    submittedSteps.insert(.grandma)
                    sendAction(role: "grandma", op: "arm", target: nil)
                    haptic(.success)
                }
                .buttonStyle(.borderedProminent).tint(.red)
                .disabled(submittedSteps.contains(.grandma))
                Spacer()
                Button("Skip") {
                    guard !submittedSteps.contains(.grandma) else { return }
                    submittedSteps.insert(.grandma)
                    sendAction(role: "grandma", op: "skip", target: nil)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(.white.opacity(0.06))
        .cornerRadius(12)
    }

    @ViewBuilder
    private var cupidCard: some View {
        if cupidUsed {
            Text("Cupid: already linked someone.")
                .padding(8)
                .background(.white.opacity(0.06))
                .cornerRadius(10)
        } else {
            TargetPicker(
                title: "Cupid: Link Fates",
                hint: "Choose one player to link with for the rest of the game.",
                players: aliveOthers,
                selection: $selectedTarget,
                allowSkip: true
            )
            HStack {
                Button(submittedSteps.contains(.cupid) ? "Submitted" : "Link") {
                    guard !submittedSteps.contains(.cupid) else { return }
                    submittedSteps.insert(.cupid)
                    if let tid = selectedTarget {
                        sendAction(role: "cupid", op: "link", target: tid)
                        cupidUsed = true
                    } else {
                        sendAction(role: "cupid", op: "skip", target: nil)
                    }
                    haptic(.success)
                }
                .buttonStyle(.borderedProminent).tint(.red)
                .disabled(submittedSteps.contains(.cupid))
                Spacer()
            }
        }
    }

    @ViewBuilder
    private var vigilanteCard: some View {
        if nightIndex < 2 {
            Text("Vigilante: available starting Night 2.")
                .padding(8)
                .background(.white.opacity(0.06))
                .cornerRadius(10)
        } else if vigilanteShots <= 0 {
            Text("Vigilante: no shots remaining.")
                .padding(8)
                .background(.white.opacity(0.06))
                .cornerRadius(10)
        } else {
            TargetPicker(
                title: "Vigilante: Optional Shot",
                hint: "Choose a target to shoot. You may also skip.",
                players: aliveOthers,
                selection: $selectedTarget,
                allowSkip: true
            )
            HStack {
                Button(submittedSteps.contains(.vigilante) ? "Submitted" : "Shoot") {
                    guard !submittedSteps.contains(.vigilante) else { return }
                    submittedSteps.insert(.vigilante)
                    if let tid = selectedTarget {
                        sendAction(role: "vigilante", op: "shoot", target: tid)
                        vigilanteShots -= 1
                    } else {
                        sendAction(role: "vigilante", op: "skip", target: nil)
                    }
                    haptic(.success)
                }
                .buttonStyle(.borderedProminent).tint(.red)
                .disabled(submittedSteps.contains(.vigilante))
                Spacer()
            }
        }
    }

    // Collates the proper card for my role for the current step
    @ViewBuilder
    private var stepContent: some View {
        switch currentStep {
        case .mafia:
            mafiaCard

        case .detective:
            if myRole == .detective {
                detectiveCard
            } else {
                waitCard("Detective is acting…")
            }

        case .doctor:
            if myRole == .doctor {
                doctorCard
            } else {
                waitCard("Doctor is acting…")
            }

        case .grandma:
            if myRole == .grandma {
                grandmaCard
            } else {
                waitCard("Grandma is arming…")
            }

        case .cupid:
            if myRole == .cupid {
                cupidCard
            } else {
                waitCard("Cupid is linking…")
            }

        case .vigilante:
            if myRole == .vigilante {
                vigilanteCard
            } else {
                waitCard("Vigilante may shoot…")
            }

        case .complete:
            Text("Resolving night…").padding()
        }
    }

    private func waitCard(_ text: String) -> some View {
        Text(text)
            .padding(8)
            .background(.white.opacity(0.06))
            .cornerRadius(10)
    }

    var body: some View {
        ZStack {
            NightOverlay()  // atmospheric gradient/vignette

            // phase toast
            VStack { PhaseToast(title: "🌙 Night – \(currentStep.title)"); Spacer() }
                .padding(.top, 6)

            VStack(spacing: 16) {
                Text(T("Night Phase","مرحلة الليل")).font(.largeTitle.bold())

                if let r = myRole {
                    Text("You are \(r.displayName)").foregroundStyle(.white.opacity(0.8))
                } else {
                    Text("Roles act now…").foregroundStyle(.white.opacity(0.7))
                }

                if !iAmAlive {
                    VStack(spacing: 8) {
                        Text("You are a Ghost (Spectator)").italic().opacity(0.8)
                        HStack {
                            Button(spectate ? "Watching…" : "Watch decisions") { spectate = true }
                                .buttonStyle(.bordered)
                            Button("Wait in Lobby") {
                                // simple client-side return to lobby snapshot
                                app.route = .lobby(room)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                Text("\(t)")
                    .font(.system(size: 56, weight: .bold))
                    .monospaced()
                    .scaleEffect(tickScale)
                    .onChange(of: t) { newValue in
                        let target: CGFloat = newValue <= 3 ? 1.18 : 1.06
                        withAnimation(.spring(response: 0.2, dampingFraction: 0.6)) { tickScale = target }
                        withAnimation(.easeOut(duration: 0.25).delay(0.2)) { tickScale = 1.0 }
                        if newValue == 3 { haptic(.warning) }
                        if newValue == 0 { haptic(.success) }
                    }

                // Mafia chat visible to mafia and moderator
                if iAmAlive && (isMafia || isModerator) {
                    MafiaChatView(ws: ws)
                }

                // Step-specific content
                stepContent

                // Moderator panel
                if isModerator { moderatorPanel }

                HStack {
                    // Host-only end game
                    if isHost {
                        Button("End Game") {
                            ws.sendJSON(["type":"end","code": room.code])
                            app.route = .landing
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                    Button(stepIndex >= steps.count-1 ? "Resolve" : "Next") {
                        nextStep()
                    }
                    .buttonStyle(.borderedProminent).tint(.red)
                }
            }
            .foregroundStyle(.white)
            .padding()
        }
        .sheet(isPresented: $showRole) {
            if let r = myRole { RoleRevealSheet(role: r) }
        }
        .onAppear {
            showRole = true
            // Build ordered steps based on living roles in room
            var seq: [NightStep] = []
            if room.players.contains(where: { $0.alive && $0.role?.alignment == .mafia }) { seq.append(.mafia) }
            if hasRole(.detective)  { seq.append(.detective) }
            if hasRole(.doctor)     { seq.append(.doctor) }
            if hasRole(.grandma)    { seq.append(.grandma) }
            if hasRole(.cupid)      { seq.append(.cupid) }
            if hasRole(.vigilante)  { seq.append(.vigilante) }
            seq.append(.complete)
            steps = seq

            t = room.timerSeconds
            Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { tm in
                if t <= 1 {
                    tm.invalidate()
                    // auto-advance when the per-step timer ends
                    nextStep()
                } else { t -= 1 }
            }
            Audio.shared.crossfade(to: "night_loop")
        }
    }
}

// MARK: - Day

struct DayView: View {
    @EnvironmentObject var app: AppState
    var room: Room
    let ws: WSClient
    let onVoteEnd: (Room)->Void   // host advances to night after finalizing

    @State private var t = 15
    @State private var selectedTarget: UUID? = nil      // nil means "Skip"
    @State private var tallies: [String:Int] = [:]      // key = "skip" or UUID.uuidString
    @State private var hasVoted = false
    @State private var showWin: String? = nil           // "town" or "mafia"

    private var alivePlayers: [Player] { room.players.filter{ $0.alive } }
    private var isHost: Bool { app.myName == room.hostName }
    private var votesIn: Int { tallies.values.reduce(0, +) }
    private var myRole: Role? {
        room.players.first(where: { $0.name == app.myName })?.role
    }
    private var isMayor: Bool { myRole == .mayor }

    // POST helper to finalize day on server
    private func postJSON(path: String, payload: [String: Any]) {
        guard let url = URL(string: "https://mafia-nights-server.onrender.com\(path)"),
              let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        URLSession.shared.dataTask(with: req) { _, _, err in
            if let err { print("POST \(path) error:", err.localizedDescription) }
        }.resume()
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(T("Day Phase","مرحلة النهار")).font(.largeTitle.bold())
            Text(T("Discuss and vote","ناقش وصوّت")).foregroundStyle(.white.opacity(0.7))

            Text("Votes: \(votesIn)/\(alivePlayers.count)")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))

            // Timer
            Text("\(t)").font(.system(size: 56, weight: .bold)).monospaced()

            // Vote choices (anonymous – only target sent)
            VStack(alignment: .leading, spacing: 8) {
                Text("Cast your vote").font(.headline)
                ForEach(alivePlayers) { p in
                    Button {
                        selectedTarget = p.id
                    } label: {
                        HStack {
                            Image(systemName: selectedTarget == p.id ? "largecircle.fill.circle" : "circle")
                            Text(p.name)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    selectedTarget = nil // Skip
                } label: {
                    HStack {
                        Image(systemName: selectedTarget == nil ? "largecircle.fill.circle" : "circle")
                        Text("Skip")
                        Spacer()
                    }
                }.buttonStyle(.plain)

                HStack {
                    Button(hasVoted ? "Vote submitted" : "Submit Vote") {
                        submitVote()
                    }
                    .disabled(hasVoted)
                    .buttonStyle(.borderedProminent)
                    .tint(.red)

                    Spacer()

                    if isHost {
                        Button("Finalize Votes") {
                            finalizeVotesAndAdvance()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding()
            .background(.white.opacity(0.06))
            .cornerRadius(12)

            // Live tally (names mapped from IDs; Skip supported)
            VStack(alignment: .leading, spacing: 6) {
                Text("Vote tally").font(.headline)
                let sorted = tallies.sorted { $0.value > $1.value }
                ForEach(sorted, id: \.key) { item in
                    let label = labelForKey(item.key)
                    HStack {
                        Text(label)
                        Spacer()
                        Text("\(item.value)")
                    }
                }
                // Mayor tie-break UI
                if isMayor {
                    let top = sorted.first?.value ?? 0
                    let tied = sorted.filter { $0.value == top }
                    if tied.count > 1 && top > 0 {
                        Divider().padding(.vertical, 6)
                        Text("Tie detected — Mayor must choose:").font(.subheadline)
                        ForEach(tied, id: \.key) { item in
                            let label = labelForKey(item.key)
                            Button(label) {
                                // Mayor chooses final target; broadcast to server
                                let key = item.key
                                ws.sendJSON(["type":"tie_break", "target": key, "from": app.myName, "code": room.code])
                                haptic(.success)
                                // Apply locally as if finalized
                                finalizeWithForcedTarget(key)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                        }
                    }
                }
            }
            .padding()
            .background(.white.opacity(0.05))
            .cornerRadius(10)

            Button("Start Night (Host)") {
                // optional manual advance without finalize
                var next = room
                next.phase = .night
                onVoteEnd(next)
                ws.sendJSON(["phase":"night","code": room.code])
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .opacity(isHost ? 1 : 0)
            .disabled(!isHost)
        }
        .foregroundStyle(.white)
        .padding()
        .onAppear {
            t = room.timerSeconds
            Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { tm in
                if t <= 1 { tm.invalidate() } else { t -= 1 }
            }
        }
        // Receive votes from others
        .onReceive(ws.$lastVote) { tuple in
            guard let tuple else { return }
            applyVote(from: tuple.from, to: tuple.target)
        }
        .alert(showWin == "town" ? "Town Wins!" : "Mafia Wins!", isPresented: Binding(
            get: { showWin != nil },
            set: { if !$0 { showWin = nil } }
        )) {
            Button("OK") {
                // Simple reset to landing; you can route to a results screen instead
                app.route = .landing
            }
        } message: {
            Text("Game over.")
        }
        .overlay(
            Group {
                if showWin != nil { Confetti() }
            }
        )
    }

    private func labelForKey(_ key: String) -> String {
        if key == "skip" { return "Skip" }
        if let uuid = UUID(uuidString: key),
           let p = room.players.first(where: { $0.id == uuid }) {
            return p.name
        }
        return key
    }

    private func submitVote() {
        hasVoted = true
        let key = selectedTarget?.uuidString ?? "skip"
        // Update local tally
        tallies[key, default: 0] += 1
        // Broadcast anonymous vote (server will echo as system "vote:target:...:from:<name>")
        ws.sendJSON(["type":"vote", "target": key, "from": app.myName, "code": room.code])
        haptic(.success)
    }

    private func applyVote(from: String, to targetKey: String) {
        // We tally counts only; anonymity kept client-side
        tallies[targetKey, default: 0] += 1
    }

    private func finalizeVotesAndAdvance() {
        // Highest tally wins; if Skip on top → no death
        let sorted = tallies.sorted { $0.value > $1.value }
        guard let top = sorted.first else {
            postJSON(path: "/finalize_day", payload: ["code": room.code])
            haptic(.success)
            advanceToNightWithoutDeath(); return
        }
        if top.key == "skip" {
            postJSON(path: "/finalize_day", payload: ["code": room.code])
            haptic(.success); advanceToNightWithoutDeath(); return
        }
        if let uuid = UUID(uuidString: top.key) {
            postJSON(path: "/finalize_day", payload: ["code": room.code])
            haptic(.success)
            eliminateAndAdvance(playerID: uuid)
        } else {
            postJSON(path: "/finalize_day", payload: ["code": room.code])
            haptic(.success)
            advanceToNightWithoutDeath()
        }
    }

    private func advanceToNightWithoutDeath() {
        var next = room
        next.phase = .night
        onVoteEnd(next)
        ws.sendJSON(["phase":"night","code": room.code])
    }

    private func eliminateAndAdvance(playerID: UUID) {
        var next = room
        if let idx = next.players.firstIndex(where: { $0.id == playerID }) {
            next.players[idx].alive = false
        }
        if let win = winner(alive: next.players) {
            showWin = win
        } else {
            next.phase = .night
            onVoteEnd(next)
            ws.sendJSON(["phase":"night","code": room.code])
        }
    }

    private func finalizeWithForcedTarget(_ key: String) {
        postJSON(path: "/finalize_day", payload: ["code": room.code])
        if key == "skip" { advanceToNightWithoutDeath(); return }
        if let uuid = UUID(uuidString: key) {
            eliminateAndAdvance(playerID: uuid)
        } else {
            advanceToNightWithoutDeath()
        }
    }
}

// MARK: - Role reveal

struct RoleRevealSheet: View {
    let role: Role
    private func desc(_ r: Role) -> String {
        switch r {
        case .mafia: return "Work with the Mafia at night."
        case .detective: return "Investigate one player each night."
        case .doctor: return "Protect one player each night."
        case .grandma: return "Attackers die unless Mafia double-target or only one Mafia remains."
        case .cupid: return "Bind two players’ fates."
        case .vigilante: return "Town killer with limited shots."
        default: return "Help your team win using your ability."
        }
    }
    var body: some View {
        VStack(spacing: 16) {
            Text("Your Role").font(.title.bold())
            Text(role.displayName)
                .font(.system(size: 36, weight: .heavy))
                .foregroundStyle(role.alignment == .mafia ? .red :
                                 role.alignment == .town  ? .green : .orange)
            Text(desc(role))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.8))
            Spacer()
        }
        .padding()
        .background(
            LinearGradient(colors: [.black, .blue.opacity(0.25)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        )
    }
}

// MARK: - Mafia chat (simple broadcast)

struct MafiaChatView: View {
    let ws: WSClient
    @State private var input = ""
    @State private var messages: [String] = []

    var body: some View {
        VStack(spacing: 8) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(messages.indices, id: \.self) { i in
                        Text(messages[i])
                            .padding(8)
                            .background(.white.opacity(0.08))
                            .cornerRadius(8)
                    }
                }
            }.frame(maxHeight: 160)

            HStack {
                TextField("Message…", text: $input)
                    .textFieldStyle(.roundedBorder)
                Button("Send") {
                    let msg = input.trimmingCharacters(in: .whitespaces)
                    guard !msg.isEmpty else { return }
                    messages.append("• \(msg)")
                    ws.sendJSON(["chat": msg])
                    input = ""
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(.black.opacity(0.25))
        .cornerRadius(12)
    }
}


// MARK: - Simple audio manager (safe no-op when files are missing)
final class Audio {
    static let shared = Audio()
    private var current: AVAudioPlayer?
    private var fading: AVAudioPlayer?

    /// Play a sound file by name (without extension). Looks for .mp3 first, then .m4a.
    func play(_ name: String, loop: Bool = true, volume: Float = 0.35) {
        guard let url = Bundle.main.url(forResource: name, withExtension: "mp3")
              ?? Bundle.main.url(forResource: name, withExtension: "m4a") else {
            print("🔇 Audio file not found:", name)
            return
        }
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.numberOfLoops = loop ? -1 : 0
            p.volume = volume
            p.prepareToPlay()
            p.play()
            current = p
        } catch {
            print("🔇 Audio error:", error.localizedDescription)
        }
    }

    /// Crossfade from current track to a new one (if available). Falls back to simple play.
    func crossfade(to name: String, duration: TimeInterval = 0.8, volume: Float = 0.35) {
        guard let url = Bundle.main.url(forResource: name, withExtension: "mp3")
              ?? Bundle.main.url(forResource: name, withExtension: "m4a") else {
            // If the target file doesn't exist, just keep current (no crash)
            print("🔇 Audio crossfade target missing:", name)
            return
        }
        do {
            let next = try AVAudioPlayer(contentsOf: url)
            next.numberOfLoops = -1
            next.volume = 0
            next.prepareToPlay()
            next.play()

            let old = current
            fading = next

            // Simple timer-based fade
            let steps = 20
            var i = 0
            Timer.scheduledTimer(withTimeInterval: max(0.02, duration / Double(steps)), repeats: true) { tm in
                i += 1
                let t = min(1.0, Double(i) / Double(steps))
                next.volume = Float(t) * volume
                old?.volume = (1 - Float(t)) * (old?.volume ?? volume)
                if i >= steps {
                    tm.invalidate()
                    old?.stop()
                    self.current = next
                    self.fading = nil
                }
            }
        } catch {
            print("🔇 Audio error:", error.localizedDescription)
            play(name, loop: true, volume: volume)
        }
    }

    func stop() {
        current?.stop()
        current = nil
    }
}
