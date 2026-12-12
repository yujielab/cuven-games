import Foundation
import Network
import Observation
import DealCore

/// 一个座位的联机会话（协议 v2，照网页端 monopoly-deal.html 的会话层移植）：
///   · 局面按编号 n 收增量补丁，打在网络层自己的那份 netBody 上，核对校验值；编号接不上 / 校验不符就要一份完整局面（sync）；
///   · 断线后带 last=n 重连：什么都没错过服务器回 resume，错过几步回一条补课更新（catchup），太久了回完整局面；
///   · 动作带唯一编号 aid，没确认前断线了，重连后用同一个编号重发，服务器保证只执行一次；
///   · 心跳：每 15 秒发 ping，6 秒没回音就当连接已死，立刻换一条；退避重连（0.15 秒起，最多 8 秒）。
@MainActor
@Observable
final class GameSession {
    enum NetState: Equatable { case idle, connecting, open, reconnecting, offline }

    enum Ended: Equatable {
        case fatal(code: String, message: String)
        case replaced
    }

    struct Notice: Equatable, Identifiable {
        enum Kind { case info, ok, warn, error }
        let id = UUID()
        let text: String
        let kind: Kind
    }

    /// 一次更新带来的事件（界面据此放动画、弹提示）。serial 每次加一，界面用它判断是不是新的一批
    struct Batch: Equatable {
        let serial: Int
        let events: [GameEvent]
        let lines: [String]
        /// 断线太久补的一大串：只更新桌面，不放特效
        let quiet: Bool
        /// 新的一局开始（发牌动画）
        let newRound: Bool
    }

    /// 对方的表情 / 聊天气泡
    struct Bubble: Equatable, Identifiable {
        let id = UUID()
        let seat: Int
        let text: String
    }

    // MARK: 界面读的状态

    private(set) var roomId: String
    private(set) var token: String
    private(set) var seat: Int
    private(set) var info: RoomInfo?
    private(set) var view: GameView?
    private(set) var options: Options?
    private(set) var discardHint: [Int]?
    private(set) var clock: ClockInfo?
    private(set) var clockDeadline: Date?
    private(set) var log: [String] = []
    private(set) var chat: [ChatMessage] = []
    private(set) var net: NetState = .idle
    private(set) var busy = false
    private(set) var batch: Batch?
    private(set) var bubble: Bubble?
    private(set) var ended: Ended?
    var notice: Notice?

    /// 匹配对局的战绩以服务器算的为准（对 AI 的局）
    @ObservationIgnored var onRecord: ((JSONValue) -> Void)?

    // MARK: 网络层

    private let urlSession: URLSession
    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    @ObservationIgnored private var opened = false
    @ObservationIgnored private var netBody: JSONValue?
    @ObservationIgnored private var netN = 0
    @ObservationIgnored private var resyncing = false
    @ObservationIgnored private var everOpen = false
    @ObservationIgnored private var justReconnected = false
    @ObservationIgnored private var retry = 0
    @ObservationIgnored private var lastRx = Date.distantPast
    @ObservationIgnored private var pingAt: Date?
    @ObservationIgnored private var slowPongs = 0
    @ObservationIgnored private var beat: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var openTimer: Task<Void, Never>?
    @ObservationIgnored private var retryTimer: Task<Void, Never>?
    @ObservationIgnored private var ackWait: Task<Void, Never>?
    @ObservationIgnored private var pending: PendingAct?
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var serial = 0
    @ObservationIgnored private var round: Int?
    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private var online = true
    /// 演示模式：不连网，局面来自 App 里带的演示文件
    @ObservationIgnored private(set) var demo = false

    init(roomId: String, token: String, seat: Int) {
        self.roomId = roomId
        self.token = token
        self.seat = seat
        let c = URLSessionConfiguration.default
        c.waitsForConnectivity = false
        urlSession = URLSession(configuration: c)
    }

    /// 演示局面（截图、预览）：直接按 welcome 处理，不连网
    static func demoSession(_ message: JSONValue) -> GameSession {
        let s = GameSession(roomId: message["room"]?["id"]?.string ?? "DEMO42", token: "", seat: message["seat"]?.int ?? 0)
        s.demo = true
        s.everOpen = true
        s.net = .open
        s.receive(message)
        return s
    }

    /// 演示：直接停在出错页
    func demoEnd(_ e: Ended) {
        guard demo else { return }
        ended = e
    }

    var me: Int { seat }
    var opponent: Int { 1 - seat }
    var myTurn: Bool { options?.yourTurn == true && view?.phase == "play" }

    func playerName(_ i: Int) -> String {
        if let v = view, v.players.indices.contains(i) { return v.players[i].name }
        return info?.player(i)?.name ?? (i == seat ? "我" : "对手")
    }

    // MARK: - 连接

    func start() {
        guard !demo else { return }
        stopped = false
        watchNetwork()
        connect()
    }

    /// 离开这一局：断开、不再重连
    func stop() {
        stopped = true
        retryTimer?.cancel()
        openTimer?.cancel()
        ackWait?.cancel()
        stopBeat()
        pathMonitor?.cancel()
        pathMonitor = nil
        if let p = pending { finish(p, ok: false, message: nil, quiet: true) }
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        opened = false
        net = .idle
    }

    /// 切回前台：连接多半被系统掐了。没连着就立刻连；连着就探一下，半死的连接 3 秒内换掉
    func wake() {
        guard !stopped, !demo, ended == nil else { return }
        if socket == nil { retry = 0; connect() } else { probe(wait: 3) }
    }

    /// 被别处顶掉以后，在这里接着打
    func takeOver() {
        ended = nil
        stopped = false
        retry = 0
        connect()
    }

    private func connect() {
        guard !stopped, ended == nil else { return }
        retryTimer?.cancel()
        openTimer?.cancel()
        stopBeat()
        if let old = socket {
            socket = nil
            old.cancel(with: .goingAway, reason: nil)
        }
        // last：这台设备看到的最后一次更新（桌面还在时才报，服务器据此只补错过的几步）
        let last = view != nil && netBody != nil ? "&last=\(netN)" : ""
        let tok = token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? token
        guard let url = URL(string: "\(Config.socketBase)/api/rooms/\(roomId)/ws?token=\(tok)&v=2\(last)") else { return }
        var req = URLRequest(url: url)
        req.setValue(Config.origin, forHTTPHeaderField: "Origin")
        req.timeoutInterval = Config.openTimeout
        let t = urlSession.webSocketTask(with: req)
        t.maximumMessageSize = 8 << 20
        socket = t
        opened = false
        net = !online ? .offline : everOpen ? .reconnecting : .connecting
        t.resume()
        listen(t)
        openTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Config.openTimeout))
            guard !Task.isCancelled, let self, self.socket === t, !self.opened else { return }
            t.cancel(with: .goingAway, reason: nil)
            self.dropped(t)
        }
    }

    private func listen(_ t: URLSessionWebSocketTask) {
        Task { [weak self] in
            while true {
                let msg: URLSessionWebSocketTask.Message
                do {
                    msg = try await t.receive()
                } catch {
                    self?.dropped(t)
                    return
                }
                guard let self, self.socket === t else { return }
                self.frame(msg, from: t)
            }
        }
    }

    private func frame(_ msg: URLSessionWebSocketTask.Message, from t: URLSessionWebSocketTask) {
        lastRx = Date()
        watchdog?.cancel()
        if !opened { didOpen(t) }
        let text: String
        switch msg {
        case .string(let s): text = s
        case .data(let d): text = String(decoding: d, as: UTF8.self)
        @unknown default: return
        }
        if text == "pong" { notePong(); return }
        guard let m = try? JSONValue.parse(text) else { return }
        receive(m)
    }

    /// 第一帧到了就算连上（服务器一连上就发 welcome / resume / 补课）
    private func didOpen(_ t: URLSessionWebSocketTask) {
        openTimer?.cancel()
        opened = true
        net = .open
        if everOpen && retry > 0 { justReconnected = true }
        everOpen = true
        retry = 0
        startBeat(t)
    }

    /// 连接断了：没确认的动作先挂着（重连后原样重发），然后按退避节奏重连
    private func dropped(_ t: URLSessionWebSocketTask) {
        guard socket === t else { return }
        socket = nil
        opened = false
        stopBeat()
        openTimer?.cancel()
        pending?.sent = false
        if !stopped && ended == nil { scheduleReconnect() }
    }

    private func scheduleReconnect() {
        retryTimer?.cancel()
        let delay: Double
        if !online { delay = 5 } else if retry == 0 { delay = 0.15 } else {
            delay = min(8, 0.6 * pow(1.6, Double(retry - 1))) * Double.random(in: 0.75...1.25)
        }
        retry += 1
        net = online ? .reconnecting : .offline
        retryTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.connect()
        }
    }

    private func watchNetwork() {
        guard pathMonitor == nil else { return }
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let was = self.online
                self.online = up
                if up && !was && self.socket == nil && !self.stopped { self.retry = 0; self.connect() }
                if !up && self.socket == nil { self.net = .offline }
            }
        }
        m.start(queue: DispatchQueue(label: "md.path"))
        pathMonitor = m
    }

    // MARK: 心跳

    private func startBeat(_ t: URLSessionWebSocketTask) {
        stopBeat()
        beat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Config.pingInterval))
                guard !Task.isCancelled, let self else { return }
                self.probe(t)
            }
        }
    }

    private func stopBeat() {
        beat?.cancel()
        beat = nil
        watchdog?.cancel()
        watchdog = nil
    }

    private func probe(_ t: URLSessionWebSocketTask? = nil, wait: TimeInterval = Config.watchdog) {
        guard let t = t ?? socket, socket === t, opened else { return }
        let at = Date()
        pingAt = at
        t.send(.string("ping")) { _ in }
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self, self.socket === t, self.lastRx < at else { return }
            t.cancel(with: .goingAway, reason: nil)
            self.dropped(t)
        }
    }

    private func notePong() {
        guard let at = pingAt else { return }
        pingAt = nil
        let rtt = Date().timeIntervalSince(at)
        slowPongs = rtt > 1.2 ? slowPongs + 1 : 0
        if slowPongs == 2 { notice = Notice(text: "网络有点慢，操作会晚一点生效", kind: .warn) }
    }

    // MARK: - 收消息（网络层：补丁、校验、补课）

    private func receive(_ m: JSONValue) {
        switch m["t"]?.string {
        case "welcome":
            resyncing = false
            netN = m["n"]?.int ?? 0
            netBody = (m["view"].map { !$0.isNull } ?? false) ? body(of: m) : nil
            welcome(m)
        case "update":
            if resyncing { return } // 已经在要完整局面了：中间这些增量没有基准，丢掉
            var next: JSONValue
            if let base = m["base"]?.int {
                guard let nb = netBody, base == netN else { resync("编号接不上"); return }
                next = JSONPatch.apply(nb, m["patch"]) ?? nb
            } else {
                next = body(of: m)
            }
            if let h = m["hash"]?.string, Canonical.hash(next) != h { resync("校验不符"); return }
            netBody = next
            netN = m["n"]?.int ?? netN
            update(m, body: next)
        case "resume": // 断线期间什么都没错过：核对一下桌面，对得上就接着打
            guard let nb = netBody, Canonical.hash(nb) == m["hash"]?.string else { resync("重连核对不符"); return }
            netN = m["n"]?.int ?? netN
            if let c = m["clock"] { setClock(c) }
            if let r = try? m["room"]?.decode(RoomInfo.self) { info = r }
            reconnected()
        case "room":
            if let r = try? m["room"]?.decode(RoomInfo.self) { info = r }
        case "ack":
            ack(m)
        case "chatlog":
            chat = (try? m["list"]?.decode([ChatMessage].self)) ?? []
        case "chat":
            if let c = try? m["m"]?.decode(ChatMessage.self) {
                chat.append(c)
                if chat.count > 80 { chat.removeFirst(chat.count - 80) }
                if c.seat != seat, !c.text.isEmpty { bubble = Bubble(seat: c.seat, text: c.text) }
            }
        case "chatNo":
            notice = Notice(text: m["message"]?.string ?? "发不出去", kind: .error)
        case "emote":
            if let s = m["seat"]?.int, let e = m["e"]?.string { bubble = Bubble(seat: s, text: e) }
        case "say":
            if let s = m["seat"]?.int, let text = m["text"]?.string { bubble = Bubble(seat: s, text: text) }
        case "award":
            break // 成就动画在第二期做
        case "replaced": // 同一个座位在别的设备上连上了：这边停下，不自动重连（否则两边互相挤）
            if let p = pending { finish(p, ok: false, message: nil, quiet: true) }
            stopForEnd(.replaced)
        case "error":
            notice = Notice(text: m["message"]?.string ?? "出错了", kind: .error)
        case "fatal":
            if let p = pending { finish(p, ok: false, message: nil, quiet: true) }
            stopForEnd(.fatal(code: m["code"]?.string ?? "", message: m["message"]?.string ?? ""))
        default:
            break
        }
    }

    private func body(of m: JSONValue) -> JSONValue {
        var o: [String: JSONValue] = ["view": m["view"] ?? .null, "discardHint": m["discardHint"] ?? .null]
        if let opt = m["options"] { o["options"] = opt }
        return .object(o)
    }

    private func resync(_ why: String) {
        resyncing = true
        netBody = nil
        print("[联机] 重新同步：\(why)")
        send(["t": "sync"])
    }

    private func reconnected() {
        if justReconnected {
            justReconnected = false
            notice = Notice(text: "已重新连接", kind: .ok)
        }
        sendPending()
    }

    private func stopForEnd(_ e: Ended) {
        ended = e
        stopped = true
        retryTimer?.cancel()
        openTimer?.cancel()
        stopBeat()
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        opened = false
        net = .idle
    }

    // MARK: 展示层：把完整局面交给界面

    private func welcome(_ m: JSONValue) {
        seat = m["seat"]?.int ?? seat
        if let r = try? m["room"]?.decode(RoomInfo.self) { info = r }
        setClock(m["clock"] ?? .null)
        if let nb = netBody {
            let newRound = view != nil && round != info?.round
            let fresh = view == nil || newRound
            show(nb)
            round = info?.round
            let lines = m["log"]?.array?.compactMap(\.string) ?? []
            log = fresh ? lines : merge(log, lines)
            serial += 1
            batch = Batch(serial: serial, events: [], lines: [], quiet: true, newRound: newRound || (view?.turn.number ?? 0) <= 1)
        } else {
            view = nil
            options = nil
            discardHint = nil
        }
        if justReconnected {
            justReconnected = false
            notice = Notice(text: "已重新连接", kind: .ok)
        }
        sendPending() // 断线前没确认的动作：用同一个编号重发，服务器只会执行一次
    }

    private func update(_ m: JSONValue, body: JSONValue) {
        if let r = try? m["room"]?.decode(RoomInfo.self) { info = r }
        setClock(m["clock"] ?? .null)
        let newRound = round != nil && round != info?.round
        show(body)
        round = info?.round
        let events = (m["events"]?.array ?? []).map(GameEvent.init(raw:))
        let lines = m["lines"]?.array?.compactMap(\.string) ?? []
        log.append(contentsOf: lines)
        if log.count > 400 { log.removeFirst(log.count - 400) }
        serial += 1
        let catchup = m["catchup"] != nil
        batch = Batch(serial: serial, events: events, lines: lines, quiet: catchup && events.count > 24, newRound: newRound)
        if let rec = m["rec"], !rec.isNull { onRecord?(rec) }
        if let t = m["timeout"], !t.isNull, let who = t["seat"]?.int { timeoutNote(t, seat: who, events: events) }
        if catchup { reconnected() }
    }

    /// 超时被代操作：写清楚替他做了什么（和网页端一样的说法）
    private func timeoutNote(_ t: JSONValue, seat who: Int, events: [GameEvent]) {
        let has = { (type: String) in events.contains { $0.type == type } }
        let what: String
        if t["kind"]?.string == "play" {
            what = has("discardRequired") ? "先弃牌" : has("autoEndTurn") ? "回合结束" : "作废 1 次出牌"
        } else {
            switch t["action"]?.string {
            case "PAY": what = "自动付款"
            case "ACCEPT": what = "自动接受"
            case "DISCARD": what = "自动弃牌"
            case "BID": what = "出价 0"
            case "GIFT": what = "自动打开礼物"
            default: what = "按建议处理"
            }
        }
        if who == seat {
            notice = Notice(text: "你超时了：\(what)", kind: .warn)
            Haptics.warning()
        } else {
            notice = Notice(text: "\(playerName(who)) 超时，\(what)", kind: .warn)
        }
    }

    private func show(_ body: JSONValue) {
        do {
            let v = try (body["view"] ?? .null).decode(GameView.self)
            var o: Options?
            if let ov = body["options"], !ov.isNull { o = try ov.decode(Options.self) }
            view = v
            options = o
            discardHint = body["discardHint"]?.array?.compactMap(\.int)
        } catch {
            print("[联机] 局面解析失败：\(error)")
            notice = Notice(text: "局面没解析出来（\(error.localizedDescription)）", kind: .error)
        }
    }

    private func setClock(_ c: JSONValue) {
        if c.isNull { clock = nil; clockDeadline = nil; return }
        guard let ci = try? c.decode(ClockInfo.self) else { return }
        clock = ci
        clockDeadline = Date().addingTimeInterval(ci.left / 1000)
    }

    /// 本机的日志 + 服务器给的最近几行：找最长的重叠接起来；接不上就以服务器的为准
    private func merge(_ local: [String], _ server: [String]) -> [String] {
        guard !local.isEmpty else { return server }
        guard !server.isEmpty else { return local }
        let maxK = min(local.count, server.count)
        for k in stride(from: maxK, through: 1, by: -1) where Array(local.suffix(k)) == Array(server.prefix(k)) {
            return local + server.dropFirst(k)
        }
        return server
    }

    // MARK: - 发动作

    private final class PendingAct {
        let aid: String
        let action: GameAction
        let n0: Int
        var sent = false
        var sentAt: Date?
        var result: Bool?
        var continuation: CheckedContinuation<Bool, Never>?
        var timer: Task<Void, Never>?
        var slow: Task<Void, Never>?

        init(aid: String, action: GameAction, n0: Int) {
            self.aid = aid
            self.action = action
            self.n0 = n0
        }
    }

    /// 发一个动作，等服务器确认。断线时不丢：连接恢复后用同一个编号重发
    @discardableResult
    func act(_ action: GameAction) async -> Bool {
        if demo { notice = Notice(text: "演示局面：不会真的发出去", kind: .info); return false }
        if pending != nil { notice = Notice(text: "上一步还在确认，稍等一下", kind: .error); return false }
        if !everOpen { notice = Notice(text: "还没连上，稍等一下", kind: .error); return false }
        let p = PendingAct(aid: Self.randomHex(10), action: action, n0: netN)
        pending = p
        busy = true
        p.timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Config.actTimeout))
            guard !Task.isCancelled, let self else { return }
            let msg = self.opened ? "没收到确认，桌面已生效就不用再点"
                : p.sentAt != nil ? "连接断了，这一下不一定生效，连上后看桌面再点" : "连接断了，这一下没发出去，连上后再点一次"
            self.finish(p, ok: false, message: msg)
        }
        // 2.6 秒没确认：探一下连接，半死的连接 3 秒内换掉，重连后用同一个编号重发
        p.slow = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2600))
            guard !Task.isCancelled, let self, self.pending === p else { return }
            self.probe(wait: 3)
        }
        sendPending()
        return await withCheckedContinuation { cont in
            if let r = p.result { cont.resume(returning: r) } else { p.continuation = cont }
        }
    }

    private func finish(_ p: PendingAct, ok: Bool, message: String?, quiet: Bool = false) {
        guard pending === p else { return }
        p.timer?.cancel()
        p.slow?.cancel()
        pending = nil
        busy = false
        if !ok && !quiet {
            let moved = netN != p.n0
            notice = Notice(text: moved ? "局面已经变了（可能已超时），这一下没有生效" : (message ?? "操作失败"), kind: .error)
            Haptics.error()
        }
        p.result = ok
        p.continuation?.resume(returning: ok)
        p.continuation = nil
    }

    private func ack(_ m: JSONValue) {
        guard let p = pending, m["id"]?.string == p.aid else { return }
        let ok = m["ok"]?.bool == true
        finish(p, ok: ok, message: m["error"]?["message"]?.string)
        // 确认到了、局面更新通常紧跟着来；2.5 秒还没来，多半是连接在两条消息之间断了：探一下、要整份局面
        if ok, let want = m["n"]?.int, want > netN {
            ackWait?.cancel()
            ackWait = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(2500))
                guard !Task.isCancelled, let self, self.netN < want, self.opened, !self.resyncing else { return }
                self.probe(wait: 3)
                self.resync("确认之后没等到局面")
            }
        }
    }

    private func sendPending() {
        guard let p = pending, !p.sent, opened, let action = try? JSONValue.from(p.action) else { return }
        if send(["t": "act", "id": .string(p.aid), "aid": .string(p.aid), "action": action]) {
            p.sent = true
            p.sentAt = Date()
        }
    }

    @discardableResult
    private func send(_ msg: JSONValue) -> Bool {
        guard let t = socket, opened, let data = try? msg.data(), let text = String(data: data, encoding: .utf8) else { return false }
        t.send(.string(text)) { _ in }
        return true
    }

    // MARK: 其他消息

    func rematch() { send(["t": "rematch"]) }

    /// 对方离线超过时限：判自己获胜
    func claimWin() { send(["t": "claim"]) }

    func emote(_ e: String) {
        if send(["t": "emote", "e": .string(e)]) { bubble = Bubble(seat: seat, text: e) }
    }

    func sendChat(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        send(["t": "chat", "text": .string(String(t.prefix(120))), "cid": .string(Self.randomHex(6))])
    }

    nonisolated static func randomHex(_ n: Int) -> String {
        let digits = Array("0123456789abcdef")
        return String((0..<(n * 2)).map { _ in digits[Int.random(in: 0..<16)] })
    }
}
