import Foundation

/// 对战服务的 HTTP 接口（开房、加入、匹配、请 AI）。和网页端 api() 一样：8 秒超时，连不上或 5xx 时退避重试两次，
/// 出错时把服务器给的中文说明原样抛出来
enum API {
    struct Failure: LocalizedError {
        let code: String?
        let message: String
        var errorDescription: String? { message }
    }

    /// 拿到的座位：房间码、第几个座位、座位凭证
    struct Seat: Decodable {
        let roomId: String
        let seat: Int
        let token: String
        let preset: String?
        let matched: Bool?
        let botAfter: Double?   // 毫秒：排队这么久还没人就请 AI
    }

    struct RoomPeek: Decodable {
        let id: String
        let started: Bool
        let mode: String?
        let players: [RoomPlayer?]
        let phase: String?
    }

    /// 匹配战绩（只存在这台设备上）：服务器按它调 AI 对手的牌力
    struct MatchRecord: Codable {
        var g = 0
        var w = 0
        var streak = 0
        var last: String?
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 8
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    /// 创建房间。claim：一串随机数，换了设备 / 清了缓存时凭它拿回座位（和网页端一样每次随机）
    static func createRoom(name: String, preset: String) async throws -> Seat {
        try await call("/api/rooms", body: ["name": name, "preset": preset, "claim": GameSession.randomHex(16)])
    }

    static func room(_ code: String) async throws -> RoomPeek {
        try await call("/api/rooms/\(code)")
    }

    static func join(_ code: String, name: String, token: String?) async throws -> Seat {
        var body: [String: Any] = ["name": name, "claim": GameSession.randomHex(16)]
        if let token { body["token"] = token }
        return try await call("/api/rooms/\(code)/join", body: body)
    }

    static func match(name: String, pid: String, record: MatchRecord, preset: String) async throws -> Seat {
        try await call("/api/match", body: ["name": name, "pid": pid, "preset": preset, "claim": GameSession.randomHex(16),
                                            "rec": ["g": record.g, "w": record.w, "streak": record.streak]])
    }

    static func cancelMatch(roomId: String) async {
        struct OK: Decodable {}
        _ = try? await call("/api/match/cancel", body: ["roomId": roomId], retries: 0) as OK
    }

    static func addBot(roomId: String, token: String, record: MatchRecord) async throws {
        struct OK: Decodable {}
        _ = try await call("/api/rooms/\(roomId)/bot", body: ["token": token, "rec": ["g": record.g, "w": record.w, "streak": record.streak]]) as OK
    }

    static func meta() async throws -> Meta {
        try await call("/api/meta")
    }

    // MARK: -

    private static func call<T: Decodable>(_ path: String, body: [String: Any]? = nil, retries: Int = 2) async throws -> T {
        var req = URLRequest(url: Config.api.appendingPathComponent(path))
        req.setValue(Config.origin, forHTTPHeaderField: "Origin")
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        var attempt = 0
        while true {
            var data: Data?
            var status = 0
            do {
                let (d, r) = try await session.data(for: req)
                data = d
                status = (r as? HTTPURLResponse)?.statusCode ?? 0
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                data = nil
            }
            if (data == nil || status >= 500), attempt < retries {
                try await Task.sleep(for: .milliseconds(400 * Int(pow(3.0, Double(attempt)))))
                attempt += 1
                continue
            }
            guard let data else { throw Failure(code: "NETWORK", message: "连不上服务器，请检查网络") }
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            if !(200..<300).contains(status) || (obj?["ok"] as? Bool) == false {
                let err = obj?["error"] as? [String: Any]
                throw Failure(code: err?["code"] as? String, message: (err?["message"] as? String) ?? "对战服务出错（\(status)）")
            }
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                throw Failure(code: "BAD_REPLY", message: "服务器的回复看不懂（\(path)）")
            }
        }
    }
}
