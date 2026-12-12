import SwiftUI
import Observation
import DealCore

/// App 的页面和流程：首页 → 开房间 / 输房间号 / 扫粒子码 / 全球匹配 → 房间（等人、匹配中、对局、出错）
@MainActor
@Observable
final class AppModel {
    enum Screen: Equatable { case home, scan, room }

    struct Match: Equatable {
        let roomId: String
        let start: Date
        var botCalled = false
    }

    /// 首页上「继续和 xx 的对局」
    struct Resumable: Equatable {
        let roomId: String
        let opponent: String
        let started: Bool
    }

    var screen: Screen = .home
    private(set) var session: GameSession?
    private(set) var match: Match?
    private(set) var resumable: Resumable?
    var working = false
    var error: String?
    var name = Profile.displayName {
        didSet { Profile.name = name }
    }
    var preset = Profile.preset {
        didSet { Profile.preset = preset }
    }

    @ObservationIgnored private var botTask: Task<Void, Never>?

    init() {
        if let demo = UserDefaults.standard.string(forKey: "MDDemo") {
            startDemo(demo)
        } else {
            Task { await refreshMeta() }
            Task { await refreshResume() }
        }
        CardImages.shared.prewarm()
    }

    func refreshMeta() async {
        if let m = try? await API.meta() { Meta.current = m }
    }

    /// 上次没打完的那一局还在不在
    func refreshResume() async {
        guard let s = Profile.lastSeat else { resumable = nil; return }
        guard let r = try? await API.room(s.roomId), r.phase != "gameOver" else { resumable = nil; return }
        let opp = r.players.indices.contains(1 - s.seat) ? r.players[1 - s.seat]?.name : nil
        guard let opp else { resumable = nil; return }
        resumable = Resumable(roomId: s.roomId, opponent: opp, started: r.started)
    }

    // MARK: - 进房间

    func createRoom() async {
        guard !working else { return }
        working = true
        defer { working = false }
        do {
            enter(try await API.createRoom(name: Profile.displayName, preset: preset))
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// 输房间号 / 扫到粒子码 / 点邀请链接：用这台设备存着的座位凭证回原座位，没有就坐空位
    @discardableResult
    func join(_ code: String) async -> Bool {
        guard !working else { return false }
        working = true
        defer { working = false }
        do {
            let saved = Profile.seat(for: code)
            enter(try await API.join(code, name: Profile.displayName, token: saved?.token))
            return true
        } catch let e as API.Failure {
            error = e.code == "FULL" ? "这个房间已经满了" : e.code == "NOT_FOUND" ? "没有这个房间，看看房间号对不对" : e.message
            return false
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func quickMatch() async {
        guard !working else { return }
        working = true
        defer { working = false }
        do {
            let s = try await API.match(name: Profile.displayName, pid: Profile.pid, record: Profile.matchRecord, preset: preset)
            enter(s)
            if s.matched != true {
                match = Match(roomId: s.roomId, start: Date())
                scheduleBot(after: (s.botAfter ?? 6000) / 1000)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// 排队这么久还没真人：请 AI 对手入座
    private func scheduleBot(after seconds: Double) {
        botTask?.cancel()
        botTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.callBot()
        }
    }

    func callBot() async {
        guard let s = session, s.view == nil else { return }
        match?.botCalled = true
        do {
            try await API.addBot(roomId: s.roomId, token: s.token, record: Profile.matchRecord)
        } catch {
            s.notice = GameSession.Notice(text: "请 AI 没成功：\(error.localizedDescription)", kind: .error)
            match?.botCalled = false
        }
    }

    func cancelMatch() async {
        if let m = match { await API.cancelMatch(roomId: m.roomId) }
        leave()
    }

    private func enter(_ s: API.Seat) {
        error = nil
        Profile.remember(roomId: s.roomId, seat: s.seat, token: s.token)
        session?.stop()
        let sess = GameSession(roomId: s.roomId, token: s.token, seat: s.seat)
        sess.onRecord = { [weak sess] rec in
            guard let sess else { return }
            Profile.adoptRecord(rec, key: "\(sess.roomId)#\(sess.info?.round ?? 0)")
        }
        session = sess
        sess.start()
        withAnimation(.snappy) { screen = .room }
    }

    /// 回首页（离开房间；座位凭证留着，之后还能回来）
    func leave() {
        botTask?.cancel()
        botTask = nil
        session?.stop()
        session = nil
        match = nil
        withAnimation(.snappy) { screen = .home }
        Task { await refreshResume() }
    }

    func resume() async {
        guard let r = resumable else { return }
        await join(r.roomId)
    }

    /// 开局了就不再算「匹配中」
    func sessionStarted() {
        botTask?.cancel()
        match = nil
    }

    /// monopolydeal://room/K7PX2M、网页版邀请链接（…#K7PX2M）
    func open(_ url: URL) {
        let raw = url.absoluteString
        let candidate = url.fragment ?? url.lastPathComponent
        guard let code = RoomCode.parse(candidate) ?? RoomCode.parse(raw) else { return }
        Task { await join(code) }
    }

    // MARK: - 演示（截图、预览）：启动参数 -MDDemo <页面>

    private func startDemo(_ page: String) {
        func load(_ name: String) -> JSONValue? {
            guard let url = Bundle.main.url(forResource: "demo-\(name)", withExtension: "json"),
                  let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONValue.parse(data)
        }
        func room(_ mode: String, opponent: Bool) -> JSONValue {
            let me: JSONValue = ["name": "我", "online": true]
            let opp: JSONValue = opponent ? ["name": "小林", "online": true] : .null
            var o: [String: JSONValue] = ["id": "K7PX2M", "preset": "balanced", "round": 0, "started": false, "claimAfter": 0]
            o["rematch"] = [false, false]
            o["score"] = [0, 0]
            o["mode"] = .string(mode)
            o["players"] = .array([me, opp])
            return .object(o)
        }
        switch page {
        case "home":
            resumable = Resumable(roomId: "K7PX2M", opponent: "小林", started: true)
        case "lobby":
            session = GameSession.demoSession(["t": "welcome", "seat": 0, "n": 0, "room": room("room", opponent: false)])
            screen = .room
        case "matching":
            session = GameSession.demoSession(["t": "welcome", "seat": 0, "n": 0, "room": room("match", opponent: false)])
            match = Match(roomId: "K7PX2M", start: Date().addingTimeInterval(-12))
            screen = .room
        case "fatal":
            let s = GameSession.demoSession(["t": "welcome", "seat": 0, "n": 0, "room": room("room", opponent: true)])
            s.demoEnd(.fatal(code: "NOT_FOUND", message: "房间不存在或已过期"))
            session = s
            screen = .room
        default:
            if let m = load(page) {
                session = GameSession.demoSession(m)
                screen = .room
            }
        }
    }
}
