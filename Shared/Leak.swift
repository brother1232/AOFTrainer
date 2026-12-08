// 用「行动频率」反推对手的期望损失。
//
// 每个决策点的 169 手牌 EV 已知（对着均衡对手打）。把对手观察到的
// 「下手次数 / 机会数」当成他实际的范围比例 q，再假设他下手用的是 EV 最高的
// 那一批牌，就能算出他每手的平均 EV；与均衡 q* 处的 EV 相减，就是每手白送多少。
//
// 三个决策点：
//   早位开池（UTG / BTN，前面没人推）  均衡 ~32%
//   小盲开池（SB，前面都弃牌）         均衡 ~62%
//   面对全下（跟注 / 弃牌）            均衡 ~22%
//
// 不需要看对手底牌，只要「他在这手推了没推」。推太宽和太怂都会被抓到，
// 且两者的损失量级不同，正好能区分「乱推」和「太紧」。

import Foundation

public enum Leak {

    public static let EARLY = 0
    public static let SB_OPEN = 1
    public static let CALL = 2

    public static let nodeName = ["早位开池", "小盲开池", "面对全下"]

    static let N = 169
    static let COMBOS = 1326.0

    static let W: [Double] = {
        var w = [Double](repeating: 0, count: 169)
        for i in 0..<13 { w[i] = 6 }
        for i in 13..<169 { w[i] = ((i - 13) % 2 == 0) ? 4 : 12 }
        return w
    }()

    struct Node {
        var comb: [Double]
        var cum: [Double]
        var qstar: Double
        var estar: Double
    }

    static let nodes: [Node] = {
        var arr: [Node] = []
        for s in 0..<3 { arr.append(build(s)) }
        return arr
    }()

    /// 汇总后的节点 EV（单位：筹码）
    public static func nodeEv(_ node: Int, _ h: Int) -> Double {
        switch node {
        case EARLY:
            return 0.5 * (Strategy.ev(.openUTG, h) + Strategy.ev(.openBTN, h))
        case SB_OPEN:
            return Strategy.ev(.openSB, h)
        default:
            var s = 0.0
            for k in 3...8 {
                if let sc = Scenario(rawValue: k) { s += Strategy.ev(sc, h) }
            }
            return s / 6.0
        }
    }

    private static func build(_ node: Int) -> Node {
        var idx = Array(0..<N)
        idx.sort { nodeEv(node, $0) > nodeEv(node, $1) }

        var comb = [Double](repeating: 0, count: N + 1)
        var cum = [Double](repeating: 0, count: N + 1)
        var cw = 0.0, ce = 0.0
        for i in 0..<N {
            let h = idx[i]
            cw += W[h]
            ce += W[h] * nodeEv(node, h)
            comb[i + 1] = cw
            cum[i + 1] = ce
        }
        var q = 0.0
        for i in 0..<N where nodeEv(node, idx[i]) > 0 {
            q += W[idx[i]] / COMBOS
        }
        var n = Node(comb: comb, cum: cum, qstar: q, estar: 0)
        n.estar = eAt(n, q)
        return n
    }

    public static func qstar(_ node: Int) -> Double { return nodes[node].qstar }

    /// 在覆盖率 q 处的每手 EV（筹码）
    static func eAt(_ n: Node, _ q: Double) -> Double {
        if q <= 0 { return 0 }
        if q >= 1 { return n.cum[N] / COMBOS }
        let target = q * COMBOS
        var lo = 0, hi = N
        while lo + 1 < hi {
            let mid = (lo + hi) / 2
            if n.comb[mid] <= target { lo = mid } else { hi = mid }
        }
        let c0 = n.comb[lo], c1 = n.comb[min(N, lo + 1)]
        let f = (c1 - c0) < 1e-9 ? 0 : (target - c0) / (c1 - c0)
        let e = n.cum[lo] + f * (n.cum[min(N, lo + 1)] - n.cum[lo])
        return e / COMBOS
    }

    public static func eAt(node: Int, q: Double) -> Double { return eAt(nodes[node], q) }

    public static func lossAt(_ node: Int, _ q: Double) -> Double {
        return max(0, nodes[node].estar - eAt(nodes[node], q))
    }

    /// 收缩后的频率：样本少时朝均衡靠，避免几手牌就下结论
    public static func qHat(_ node: Int, _ n: Int, _ k: Int) -> Double {
        if n <= 0 { return qstar(node) }
        let prior = 12.0
        return (Double(k) + prior * qstar(node)) / (Double(n) + prior)
    }

    static func nodeLoss(_ node: Int, _ n: Int, _ k: Int) -> Double {
        if n <= 0 { return 0 }
        return lossAt(node, qHat(node, n, k)) * Double(n)
    }

    /// 每 100 手预计送出的 bb（正数 = 在送）
    public static func bb100(_ hands: Int, _ n: [Int], _ k: [Int]) -> Double {
        if hands <= 0 { return 0 }
        var chips = 0.0
        for s in 0..<3 { chips += nodeLoss(s, n[s], k[s]) }
        return chips / Double(hands) * 25.0      // 每 bb = 4 筹码
    }

    /// 一句话诊断：挑「偏离 × 样本可信度」最大的那个决策点
    public static func verdict(_ hands: Int, _ n: [Int], _ k: [Int]) -> String {
        if hands < 10 { return "样本太少" }
        var worst = -1
        var dev = 0.0, best = 0.0
        for s in 0..<3 {
            if n[s] < 5 { continue }
            let d = qHat(s, n[s], k[s]) - qstar(s)
            let score = abs(d) * (Double(n[s]) / (Double(n[s]) + 15.0))
            if score > best { best = score; dev = d; worst = s }
        }
        if worst < 0 || best < 0.06 { return "接近均衡" }
        let loose = dev > 0
        if worst == CALL { return loose ? "跟注过宽" : "弃牌过多" }
        if worst == SB_OPEN { return loose ? "小盲乱推" : "小盲太紧" }
        return loose ? "早位乱推" : "早位太紧"
    }

    /// 详细报告
    public static func detail(_ hands: Int, _ n: [Int], _ k: [Int], _ bb100: Double) -> String {
        var sb = ""
        sb += String(format: "观察 %d 手，估计每 100 手 %+.1f bb\n", hands, -bb100)
        sb += "（负数=在送筹码，括号里是均衡频率）\n"
        for s in 0..<3 {
            if n[s] == 0 { continue }
            let q = qHat(s, n[s], k[s])
            let loss = nodeLoss(s, n[s], k[s])
            sb += String(format: "%@  %d 次  下手率 %.0f%% (均衡 %.0f%%)  损失 %+.2f 筹码\n",
                         nodeName[s], n[s], q * 100, qstar(s) * 100, -loss)
        }
        if hands < 30 { sb += "\n样本还少，结论会随观察手数继续变化。\n" }
        return sb
    }
}
