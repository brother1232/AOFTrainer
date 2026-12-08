// 把识别结果翻译成建议，并负责去抖。

import Foundation

public final class Decision {
    public var card1 = -1
    public var card2 = -1
    public var pos = -1
    public var scen = -1
    public var hand = -1
    public var eq: Double = 0
    public var ev: Double = 0
    public var jam = false
    public var handText = ""
    public var posText = ""
    public var tag = ""
    public var conf: Float = 1
    public var unsure = false
    public var actionText = ""
    public init() {}

    public var copiable: Decision {
        let d = Decision()
        d.card1 = card1; d.card2 = card2; d.pos = pos; d.scen = scen; d.hand = hand
        d.eq = eq; d.ev = ev; d.jam = jam; d.handText = handText; d.posText = posText
        d.tag = tag; d.conf = conf; d.unsure = unsure; d.actionText = actionText
        return d
    }
}

public protocol EngineSink: AnyObject {
    func onUpdate(_ d: Decision)
    func onIdle()
}

public final class Engine {

    /// 供界面读取的最近一次决策
    public static var last: Decision?

    private weak var sink: EngineSink?
    private var cur = Decision()
    private var stableKey = -1
    private var stableN = 0
    private var lastSeen: Double = 0
    private var lastPos = -1
    private var lastPosTs: Double = 0
    private var lastLogged = ""
    private var lastLogTs: Double = 0

    public var clock: () -> Double = { Date().timeIntervalSince1970 * 1000 }

    public init(sink: EngineSink?) {
        self.sink = sink
    }

    public func reset() {
        stableKey = -1
        stableN = 0
        cur = Decision()
    }

    public var current: Decision { return cur }

    /// 每帧调用
    public func onFrame(_ r: Recognizer.Result) {
        let now = clock()
        if !r.ok {
            if now - lastSeen > 1200 { sink?.onIdle() }
            stableKey = -1
            stableN = 0
            return
        }
        lastSeen = now

        let key = r.card1 * 10000 + r.card2 * 100 + (r.pos + 1) * 10 + (r.potLevel + 1)
        if key == stableKey {
            stableN += 1
        } else {
            stableKey = key
            stableN = 1
        }
        if stableN < 2 { return }      // 连续两帧一致才采信

        build(r)
        if let s = sink { s.onUpdate(cur) }
        maybeLog()
    }

    private func build(_ r: Recognizer.Result) {
        let hand = Cards.handClass(r.card1, r.card2)
        var pos = r.pos
        let now = clock()

        if pos >= 0 {
            lastPos = pos
            lastPosTs = now
        } else if r.chips < 0 && lastPos >= 0 && now - lastPosTs < 6000 {
            pos = lastPos          // 筹码读不到（例如已经 All-In），沿用本手已知位置
        }
        // 32 个筹码可能是 UTG 也可能是 BTN：底池涨了说明前面有人全下 -> BTN
        if pos < 0 {
            pos = r.potLevel > 0 ? Position.btn : Position.utg
        }

        var scen: Int
        let opps = r.potLevel <= 0 ? 0 : r.potLevel
        if r.scenHint == -2 {
            scen = -1                                   // 都弃牌，白拿盲注
        } else if r.scenHint >= 0 {
            scen = r.scenHint                           // 由牌局跟踪给出的精确决策点
        } else if pos == Position.bb {
            if opps <= 0 { scen = Scenario.bbVsUTG.rawValue }
            else if opps == 1 { scen = Scenario.bbVsUTG.rawValue }     // 单挑，取最紧的一档
            else if opps == 2 { scen = Scenario.bbVsBTN.rawValue }
            else { scen = Scenario.bbVsSB.rawValue }
        } else if pos == Position.sb {
            if opps <= 0 { scen = Scenario.openSB.rawValue }
            else if opps >= 2 { scen = Scenario.sbVsBTN.rawValue }
            else { scen = Scenario.sbVsUTG.rawValue }
        } else if pos == Position.btn {
            scen = opps <= 0 ? Scenario.openBTN.rawValue : Scenario.btnVsUTG.rawValue
        } else {
            scen = Scenario.openUTG.rawValue
        }

        cur.actionText = ""
        cur.card1 = r.card1
        cur.card2 = r.card2
        cur.pos = pos
        cur.hand = hand
        cur.handText = Cards.name(r.card1) + " " + Cards.name(r.card2)
        cur.conf = min(r.conf1, r.conf2)

        if scen < 0 {
            cur.scen = -1
            cur.eq = 0
            cur.ev = 0
            cur.jam = false
            cur.posText = "BB"
            cur.tag = "无人全下 · 白拿盲注"
            cur.actionText = "无需行动"
            cur.unsure = false
            Engine.last = cur.copiable
            return
        }

        cur.scen = scen
        let sc = Scenario(rawValue: scen) ?? .openUTG
        cur.eq = Strategy.equity(sc, hand)
        cur.ev = Strategy.ev(sc, hand)
        cur.jam = cur.ev > 0
        cur.posText = Position.name(pos)
        cur.tag = r.chips > 0 ? "\(r.chips)筹码" : "位置?"
        cur.unsure = cur.conf < 0.60
        Engine.last = cur.copiable
    }

    private func maybeLog() {
        let sig = "\(cur.card1)_\(cur.card2)_\(cur.pos)"
        let now = clock()
        if sig == lastLogged && now - lastLogTs < 8000 { return }
        lastLogged = sig
        lastLogTs = now
        HandLog.add(now: now, pos: cur.pos, hand: cur.hand, jam: cur.jam,
                    ev: cur.ev, eq: cur.eq, cards: cur.handText)
    }
}

/// 自己的每一手，落到共享目录，可直接导出
public enum HandLog {
    private static var url: URL?
    private static let lock = NSLock()

    public static func configure(directory: URL) {
        lock.lock(); defer { lock.unlock() }
        url = directory.appendingPathComponent("hands.csv")
        if let u = url, !FileManager.default.fileExists(atPath: u.path) {
            let head = "时间,位置,手牌,建议,EV,胜率\n"
            try? head.data(using: .utf8)?.write(to: u, options: .atomic)
        }
    }

    public static func add(now: Double, pos: Int, hand: Int, jam: Bool,
                           ev: Double, eq: Double, cards: String) {
        lock.lock(); defer { lock.unlock() }
        guard let u = url else { return }
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm:ss"
        let ts = df.string(from: Date(timeIntervalSince1970: now / 1000))
        let line = "\(ts),\(Position.name(pos)),\(cards),\(jam ? "全下" : "弃牌"),"
            + String(format: "%.2f,%.1f%%\n", ev, eq * 100)
        if let fh = try? FileHandle(forWritingTo: u) {
            fh.seekToEndOfFile()
            if let d = line.data(using: .utf8) { fh.write(d) }
            try? fh.close()
        }
    }

    public static func url_() -> URL? { return url }
}
