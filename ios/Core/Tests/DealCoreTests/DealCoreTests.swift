import XCTest
@testable import DealCore

/// 向量由 JS 生成（服务器 monopoly-deal-worker.js 里的 canon / hashOf / diffJson、网页端的 parseCode，跑真实对局取局面），
/// 这里逐条核对 Swift 的实现：两端算出的校验值必须一字不差，否则每次更新都会触发重新同步。
final class DealCoreTests: XCTestCase {
    private struct HashCase: Decodable { let value: JSONValue; let canon: String; let hash: String }
    private struct PatchCase: Decodable { let base: JSONValue; let patch: JSONValue?; let result: JSONValue; let hash: String }
    private struct CodeCase: Decodable { let raw: String; let code: String? }
    private struct Vectors: Decodable { let hashes: [HashCase]; let patches: [PatchCase]; let codes: [CodeCase] }

    private func vectors() throws -> Vectors {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "vectors", withExtension: "json"))
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }

    func testCanonicalAndHash() throws {
        let v = try vectors()
        XCTAssertFalse(v.hashes.isEmpty)
        for (i, c) in v.hashes.enumerated() {
            XCTAssertEqual(Canonical.string(c.value), c.canon, "规范化文本 #\(i)")
            XCTAssertEqual(Canonical.hash(c.value), c.hash, "校验值 #\(i)")
        }
    }

    func testPatch() throws {
        let v = try vectors()
        XCTAssertFalse(v.patches.isEmpty)
        for (i, c) in v.patches.enumerated() {
            let got = JSONPatch.apply(c.base, c.patch) ?? .null
            XCTAssertEqual(Canonical.string(got), Canonical.string(c.result), "补丁 #\(i)")
            XCTAssertEqual(Canonical.hash(got), c.hash, "补丁后的校验值 #\(i)")
        }
    }

    func testRoomCodeParse() throws {
        for c in try vectors().codes {
            XCTAssertEqual(RoomCode.parse(c.raw), c.code, "解析 \(c.raw)")
        }
    }

    func testRoomCodePackRoundTrip() {
        for _ in 0..<500 {
            let code = String((0..<6).map { _ in RoomCode.alphabet.randomElement()! })
            let packed = RoomCode.pack(code)
            XCTAssertNotNil(packed)
            XCTAssertEqual(RoomCode.unpack(packed!), code)
            let nonce = RoomPairCode.randomNonce()
            let pair = RoomPairCode.encode(room: code, nonce: nonce)!
            XCTAssertNotEqual(pair.id, 0)
            XCTAssertNotEqual(pair.secret, 0)
            XCTAssertLessThan(pair.id, 1 << 24)
            XCTAssertEqual(RoomPairCode.decode(id: pair.id, secret: pair.secret), code)
        }
        XCTAssertNil(RoomPairCode.decode(id: 0x12_3456, secret: 0xDEAD_BEEF), "别的粒子码（标记不对）不能当成房间")
        XCTAssertNil(RoomCode.pack("O0I1AB"))
    }

    func testJSNumbers() {
        XCTAssertEqual(Canonical.jsNumber(0), "0")
        XCTAssertEqual(Canonical.jsNumber(-0.0), "0")
        XCTAssertEqual(Canonical.jsNumber(42), "42")
        XCTAssertEqual(Canonical.jsNumber(-7), "-7")
        XCTAssertEqual(Canonical.jsNumber(0.5), "0.5")
        XCTAssertEqual(Canonical.jsNumber(1e21), "1e+21")
        XCTAssertEqual(Canonical.jsNumber(1e-7), "1e-7")
        XCTAssertEqual(Canonical.jsNumber(0.000001), "0.000001")
        XCTAssertEqual(Canonical.jsNumber(123.456), "123.456")
    }

    func testValueDecodingKeepsTypes() throws {
        let v = try JSONValue.parse(#"{"a":true,"b":1,"c":"1","d":null,"e":[0,false]}"#)
        XCTAssertEqual(v["a"], .bool(true))
        XCTAssertEqual(v["b"], .number(1))
        XCTAssertEqual(v["c"], .string("1"))
        XCTAssertEqual(v["d"], .null)
        XCTAssertEqual(v["e"], .array([.number(0), .bool(false)]))
    }
}
