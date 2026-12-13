import XCTest
@testable import DealCore

/// 牌桌几何：用例由 JS 版引擎生成（JS 版先对着浏览器里的网页端逐项核对过），这里逐项核对 Swift 版
final class TableLayoutTests: XCTestCase {
    private struct Item: Decodable { let kind: String; let n: Int; let capW: Double; let capWT: Double }
    private struct Input: Decodable {
        let W: Double, H: Double, safe: [Double], ratio: Double
        let me: [Item], opp: [Item], zcMe: [Double], zcOpp: [Double], handN: Int, stake: Int
    }
    private struct ZItem: Decodable {
        let index: Int, x: Double, y: Double, ar: Double, w: Double, h: Double, stW: Double, stH: Double, tight: Bool, quad: [Double]
    }
    private struct Zone: Decodable {
        let items: [ZItem], zcount: [Double]?, tw: Double, arcPath: String, a0: Double, range: [Double]?
    }
    private struct Mid: Decodable { let stage: [Double], sideOpp: [Double], sideMe: [Double] }
    private struct VR: Decodable { let bar: [Double], opp: [Double], mid: [Double], me: [Double], hand: [Double], dock: [Double] }
    private struct Out: Decodable { let V: VR, hand: [[Double]], opp: Zone, me: Zone, mid: Mid, handArc: String }
    private struct Case: Decodable { let name: String, input: Input, out: Out }
    private struct Fixtures: Decodable { let cases: [Case] }

    private func fixtures() throws -> [Case] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "table-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url)).cases
    }

    private func side(_ items: [Item], _ zc: [Double]) -> SideInput {
        SideInput(items: items.map { ItemInput(kind: $0.kind == "bank" ? .bank : .set, n: $0.n, capW: $0.capW, capWT: $0.capWT) }, zcW: zc[0], zcH: zc[1])
    }

    private func near(_ a: Double, _ b: Double, _ what: @autoclosure () -> String, tol: Double = 0.01) {
        XCTAssert(abs(a - b) <= tol, "\(what()): swift \(a) vs js \(b)")
    }

    private func nums(_ s: String) -> [Double] {
        let re = try! NSRegularExpression(pattern: "-?[0-9.]+")
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Double((s as NSString).substring(with: $0.range)) }
    }

    private func shape(_ s: String) -> String {
        s.replacingOccurrences(of: "-?[0-9.]+", with: "#", options: .regularExpression).replacingOccurrences(of: " ", with: "")
    }

    private func samePath(_ swift: [PathCmd], _ js: String, _ what: String) {
        let s = PathCmd.svg(swift)
        XCTAssertEqual(shape(s), shape(js), "\(what) 路径的命令")
        let a = nums(s), b = nums(js)
        XCTAssertEqual(a.count, b.count, "\(what) 路径的数字个数")
        for (i, (x, y)) in zip(a, b).enumerated() { near(x, y, "\(what) 路径第 \(i) 个数", tol: 0.11) }
    }

    private func zone(_ z: ZoneLayout, _ w: Zone, _ name: String) {
        XCTAssertEqual(z.items.count, w.items.count, "\(name) 项数")
        near(z.tw, w.tw, "\(name).tw")
        for (k, (it, wi)) in zip(z.items, w.items).enumerated() {
            let p = "\(name)[\(k)]"
            XCTAssertEqual(it.index, wi.index, "\(p).index")
            near(it.x, wi.x, "\(p).x"); near(it.y, wi.y, "\(p).y"); near(it.ar, wi.ar, "\(p).ar", tol: 1e-4)
            near(it.w, wi.w, "\(p).w"); near(it.h, wi.h, "\(p).h"); near(it.stW, wi.stW, "\(p).stW"); near(it.stH, wi.stH, "\(p).stH")
            XCTAssertEqual(it.tight, wi.tight, "\(p).tight")
            let q = it.quad.flatMap { [$0.x, $0.y] }
            for (j, (a, b)) in zip(q, wi.quad).enumerated() { near(a, b, "\(p).quad[\(j)]") }
        }
        if let wz = w.zcount, let zc = z.zcount {
            near(zc.left, wz[0], "\(name).zcount.left"); near(zc.top, wz[1], "\(name).zcount.top"); near(zc.rot, wz[2], "\(name).zcount.rot", tol: 1e-4)
        } else {
            XCTAssertEqual(z.zcount == nil, w.zcount == nil, "\(name).zcount")
        }
        near(z.a0, w.a0, "\(name).a0", tol: 1e-4)
        XCTAssertEqual(z.range == nil, w.range == nil, "\(name).range")
        samePath(z.arcPath, w.arcPath, "\(name).arc")
    }

    func testTableLayoutMatchesJS() throws {
        let cases = try fixtures()
        XCTAssertGreaterThan(cases.count, 40)
        for c in cases {
            let i = c.input
            let inp = TableInput(W: i.W, H: i.H, safe: TInsets(t: i.safe[0], r: i.safe[1], b: i.safe[2], l: i.safe[3]), ratio: i.ratio,
                                 me: side(i.me, i.zcMe), opp: side(i.opp, i.zcOpp), handN: i.handN, stake: i.stake)
            let L = TableLayout.compute(inp)
            let o = c.out
            func rect(_ r: TRect, _ w: [Double], _ n: String) {
                near(r.x, w[0], "\(c.name) V.\(n).x"); near(r.y, w[1], "\(c.name) V.\(n).y"); near(r.w, w[2], "\(c.name) V.\(n).w"); near(r.h, w[3], "\(c.name) V.\(n).h")
            }
            rect(L.V.bar, o.V.bar, "bar"); rect(L.V.opp, o.V.opp, "opp"); rect(L.V.mid, o.V.mid, "mid")
            rect(L.V.me, o.V.me, "me"); rect(L.V.hand, o.V.hand, "hand"); rect(L.V.dock, o.V.dock, "dock")
            XCTAssertEqual(L.hand.cards.count, o.hand.count, "\(c.name) 手牌张数")
            for (k, (h, w)) in zip(L.hand.cards, o.hand).enumerated() {
                near(h.left, w[0], "\(c.name) hand[\(k)].left"); near(h.top, w[1], "\(c.name) hand[\(k)].top")
                near(h.w, w[2], "\(c.name) hand[\(k)].w"); near(h.h, w[3], "\(c.name) hand[\(k)].h")
                near(h.r, w[4], "\(c.name) hand[\(k)].r"); near(h.y, w[5], "\(c.name) hand[\(k)].y")
            }
            zone(L.opp, o.opp, "\(c.name) opp")
            zone(L.me, o.me, "\(c.name) me")
            near(L.mid.stageLeft, o.mid.stage[0], "\(c.name) stage.left"); near(L.mid.stageTop, o.mid.stage[1], "\(c.name) stage.top")
            near(L.mid.D, o.mid.stage[2], "\(c.name) stage.D")
            near(L.mid.sideOpp.left, o.mid.sideOpp[0], "\(c.name) sideOpp.left"); near(L.mid.sideOpp.top, o.mid.sideOpp[1], "\(c.name) sideOpp.top")
            near(L.mid.sideOpp.scale, o.mid.sideOpp[2], "\(c.name) sideOpp.scale")
            near(L.mid.sideMe.left, o.mid.sideMe[0], "\(c.name) sideMe.left"); near(L.mid.sideMe.top, o.mid.sideMe[1], "\(c.name) sideMe.top")
            samePath(L.handArc, o.handArc, "\(c.name) handArc")
        }
    }

    func testQuadMatrixMapsCorners() {
        let q = [TPoint(3, 4), TPoint(70, 1), TPoint(66, 120), TPoint(8, 110)]
        let m = Projective.quad(w: 64, h: 96, q)
        let corners = [m.apply(0, 0), m.apply(64, 0), m.apply(64, 96), m.apply(0, 96)]
        for (a, b) in zip(corners, q) {
            XCTAssertEqual(a.x, b.x, accuracy: 1e-9)
            XCTAssertEqual(a.y, b.y, accuracy: 1e-9)
        }
    }
}
