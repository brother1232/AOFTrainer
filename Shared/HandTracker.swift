// 一手牌的状态机：开手 -> 记录每家「下手了没有」 -> 收手时结算进对手库。
//
// 全下赛制只有两个动作，所以「筹码没清零 = 弃牌」，不需要识别弃牌动画。
// 位置：28=BB、30=SB、32=UTG/BTN。三个座位都在时，按「离我顺时针的距离」
// 排一次序，再用筹码自校验（BB 必是 28、SB 必是 30）；座位不全时退回纯筹码判断，
// 分不清的就干脆不计，宁可少算也不给错结论。

import Foundation

public final class HandTracker {

    final class St {
        var opp: Opp
        var startChips = -1
        var pos = -1
        var zeroTs: Double = 0
        var zeroStreak = 0
        var ang: Float = .nan
        init(_ o: Opp) { opp = o }
    }

    public var hands = 0
    public var handPos = -1

    private var cur: [Int: St] = [:]
    private var active = false
    private var assigned = false
    private var handStart: Double = 0
    private var lastCardsTs: Double = 0
    private var lastKey = -1
    private var pendKey = -1
    private var pendKeyN = 0
    private var prevPos = -1
    private var myJam = false
    private var myZeroStreak = 0
    private var myZeroTs: Double = 0
    private var myCx: Float = .nan
    private var myCy: Float = .nan

    private var pendN: [String: Int] = [:]
    private var pendF: [String: [Float]] = [:]
    private var pendC: [String: RawImage] = [:]

    /// 便于离线验证：可注入虚拟时钟（毫秒）
    public var clock: () -> Double = { Date().timeIntervalSince1970 * 1000 }

    public init() {}

    // MARK: - 每帧

    public func onFrame(_ r: Recognizer.Result, _ sf: SeatFrame?) {
        let now = clock()

        if let sf = sf { ingest(sf, now) }

        if r.ok {
            let key = r.card1 * 100 + r.card2
            if !active {
                openHand(now)
                lastKey = key
                pendKeyN = 0
            } else if key != lastKey {
                // 单帧认错牌很常见：连续两帧都是新牌才换手
                if key == pendKey { pendKeyN += 1 }
                else { pendKey = key; pendKeyN = 1 }
                if pendKeyN >= 2 {
                    closeHand(now)
                    openHand(now)
                    lastKey = key
                    pendKeyN = 0
                }
            } else {
                pendKeyN = 0
            }
            lastCardsTs = now
        } else if active && now - lastCardsTs > 1200 {
            closeHand(now)
        }

        if active {
            if handPos < 0 { handPos = resolveMyPos(r, prevPos) }
            if r.chips == 0 {
                myZeroStreak += 1
                if myZeroStreak >= 2 && myZeroTs == 0 { myZeroTs = now }
            } else if r.chips > 0 {
                myZeroStreak = 0
            }
            if !assigned && handPos >= 0 && cur.count >= 2 { assignPositions() }
        }
    }

    private func ingest(_ sf: SeatFrame, _ now: Double) {
        for s in sf.seats {
            if s.isMine {
                myCx = s.cx
                myCy = s.cy
                continue
            }
            guard let f = s.feat else { continue }

            var o = Opponents.shared.match(f)
            if o == nil {
                let key = HandTracker.keyOf(f)
                let c = pendN[key] ?? 0
                pendN[key] = c + 1
                pendF[key] = f
                pendC[key] = s.crop
                if (pendN[key] ?? 0) < 3 { continue }
                o = Opponents.shared.matchOrCreate(f, s.crop)
                pendN.removeValue(forKey: key)
                pendF.removeValue(forKey: key)
                pendC.removeValue(forKey: key)
                if o == nil { continue }
            }
            guard let opp = o else { continue }

            var st: St
            if let e = cur[opp.id] {
                st = e
            } else {
                if !active { continue }
                st = St(opp)
                cur[opp.id] = st
            }
            if !myCx.isNaN && !s.cx.isNaN {
                let dx = Double(s.cx - myCx), dy = Double(s.cy - myCy)
                var ang = Float(atan2(dx, -dy) * 180.0 / Double.pi)   // 0=正上，正=顺时针
                if ang < -180 { ang += 360 }
                st.ang = ang
            }
            if s.chips < 0 { continue }

            if st.startChips < 0 && s.chips > 0 && now - handStart < 3500 {
                st.startChips = s.chips
            }
            // 必须先看到过正筹码，才认「清零」——否则上一手残留的 0 会被当成本手全下
            if st.startChips <= 0 { continue }
            if s.chips == 0 {
                st.zeroStreak += 1
                if st.zeroStreak >= 2 && st.zeroTs == 0 { st.zeroTs = now }
            } else {
                st.zeroStreak = 0
            }
        }
    }

    private static func keyOf(_ f: [Float]) -> String {
        var sb = ""
        var i = 0
        while i < f.count {
            sb += "\(Int(f[i] * 12)),"
            i += 8
        }
        return sb
    }

    private func resolveMyPos(_ r: Recognizer.Result, _ prev: Int) -> Int {
        let c = r.chips
        if c == 30 { return Position.sb }
        if c == 28 { return Position.bb }
        if c == 0 && prev >= 0 { return prev }
        if c == 32 {
            if prev >= 0 { return (prev + 1) % 4 }
            return r.potLevel > 0 ? Position.btn : Position.utg
        }
        return -1
    }

    // MARK: - 位置

    /// 顺时针第 k 个座位 = (我的位置 + k) % 4
    private func assignPositions() {
        var list: [St] = []
        for (_, s) in cur where !s.ang.isNaN && s.startChips > 0 { list.append(s) }
        if list.count < 2 { return }
        list.sort { $0.ang < $1.ang }

        if list.count == 3 {
            var bestOff = 0, bestScore = -1
            for off in 0..<3 {
                var score = 0
                for i in 0..<3 {
                    let pos = (handPos + 1 + ((i + off) % 3)) % 4
                    if HandTracker.expectChips(pos) == list[i].startChips { score += 1 }
                }
                if score > bestScore { bestScore = score; bestOff = off }
            }
            if bestScore >= 2 {
                for i in 0..<3 {
                    list[i].pos = (handPos + 1 + ((i + bestOff) % 3)) % 4
                }
                assigned = true
                return
            }
        }
        // 座位不全或校验不过：只认 28/30，32 留空
        for s in list {
            if s.startChips == 28 { s.pos = Position.bb }
            else if s.startChips == 30 { s.pos = Position.sb }
            else { s.pos = -1 }
        }
        assigned = true
    }

    private static func expectChips(_ pos: Int) -> Int {
        if pos == Position.bb { return 28 }
        if pos == Position.sb { return 30 }
        return 32
    }

    // MARK: - 开收手

    private func openHand(_ now: Double) {
        active = true
        assigned = false
        handStart = now
        handPos = -1
        myJam = false
        myZeroStreak = 0
        myZeroTs = 0
        lastKey = -1
        pendKey = -1
        pendKeyN = 0
        lastCardsTs = now
        cur.removeAll()
    }

    private func closeHand(_ now: Double) {
        if !active { return }
        active = false
        let valid = handPos >= 0 && now - handStart >= 600 && !cur.isEmpty
        if !valid {
            resetHand()
            return
        }
        let all = Array(cur.values)

        var firstZero = myZeroTs
        for s in all {
            if s.zeroTs > 0 && (firstZero == 0 || s.zeroTs < firstZero) { firstZero = s.zeroTs }
        }
        let anyZero = firstZero > 0

        for s in all {
            if s.startChips <= 0 { continue }

            var node = -1
            var jam = false
            let first = s.zeroTs > 0 && anyZero && (s.zeroTs - firstZero) <= 300

            if s.zeroTs > 0 {
                jam = true
                node = first ? (s.startChips == 30 ? Leak.SB_OPEN : Leak.EARLY) : Leak.CALL
            } else if s.startChips == 28 {
                node = anyZero ? Leak.CALL : -1                       // BB 没人推就不用动
            } else if s.startChips == 30 {
                node = anyZero ? Leak.CALL : Leak.SB_OPEN
            } else {
                if !anyZero {
                    node = Leak.EARLY
                } else if s.pos == Position.utg {
                    node = Leak.EARLY                                  // 第一个行动
                } else if s.pos == Position.btn {
                    node = Leak.CALL                                   // 前面 UTG 推了
                } else if handPos == Position.utg {
                    node = Leak.CALL                                   // 另一个早位就是 BTN
                } else if handPos == Position.btn {
                    node = Leak.EARLY                                  // 另一个早位是 UTG
                } else {
                    node = -1                                          // 分不清，跳过
                }
            }
            if node >= 0 {
                Opponents.shared.countHand(s.opp)      // 只有真正参与过决策才算一手
                Opponents.shared.record(s.opp, node, jam)
            }
        }
        hands += 1
        prevPos = handPos
        resetHand()
    }

    private func resetHand() {
        cur.removeAll()
        handPos = -1
        myJam = false
        myZeroStreak = 0
        myZeroTs = 0
        assigned = false
    }

    public func scenHint() -> Int {
        if handPos < 0 { return -3 }
        var j = [false, false, false, false]
        for (_, s) in cur {
            if s.zeroTs > 0 && s.pos >= 0 { j[s.pos] = true }
        }
        if myJam { j[handPos] = true }

        switch handPos {
        case Position.utg:
            return Scenario.openUTG.rawValue
        case Position.btn:
            return j[Position.utg] ? Scenario.btnVsUTG.rawValue : Scenario.openBTN.rawValue
        case Position.sb:
            if j[Position.btn] { return Scenario.sbVsBTN.rawValue }
            if j[Position.utg] { return Scenario.sbVsUTG.rawValue }
            return Scenario.openSB.rawValue
        case Position.bb:
            if j[Position.sb] { return Scenario.bbVsSB.rawValue }
            if j[Position.btn] { return Scenario.bbVsBTN.rawValue }
            if j[Position.utg] { return Scenario.bbVsUTG.rawValue }
            return -2
        default:
            return -3
        }
    }

    public func flush() {
        closeHand(clock())
    }

    public func reset() {
        active = false
        prevPos = -1
        resetHand()
        pendN.removeAll()
        pendF.removeAll()
        pendC.removeAll()
    }
}
