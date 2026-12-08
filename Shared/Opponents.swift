// 对手库：靠昵称图像指纹认人（不做 OCR），每人累计 3 个决策点的「机会数 / 下手数」。
// 昵称小图一起存盘，界面上直接显示，和游戏里显示的一模一样。
//
// 目录由外部注入（App Group 共享容器），因为广播扩展和主 App 是两个进程，
// 必须读写同一份数据。

import Foundation

public final class Opp {
    public var id = 0
    public var label = ""
    public var feat: [Float]?
    public var featMax: Float = 1
    public var hands = 0
    public var n = [0, 0, 0]
    public var k = [0, 0, 0]
    public var lastSeen: Double = 0
    public var firstSeen: Double = 0

    private var picCache: RawImage?
    private var picTried = false

    public init() {}

    public func pic() -> RawImage? {
        if let p = picCache { return p }
        if picTried { return picCache }
        picTried = true
        if let u = Opponents.shared.picURL(id) {
            if let d = try? Data(contentsOf: u) {
                picCache = RawImage.decode(d)
            }
        }
        return picCache
    }

    public func setPic(_ img: RawImage?) {
        picCache = img
        picTried = img != nil
    }

    public func bb100() -> Double {
        return Leak.bb100(hands, n, k)
    }

    public func display() -> String {
        return label.isEmpty ? "对手#\(id)" : label
    }
}

public final class Opponents {

    public static let shared = Opponents()

    private var all: [Opp] = []
    private var dir: URL?
    private var file: URL?
    private var nextId = 1
    private var lastSave: Double = 0
    private var loaded = false
    private let lock = NSLock()

    private init() {}

    public func configure(directory: URL) {
        lock.lock(); defer { lock.unlock() }
        if loaded { return }
        dir = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        file = directory.appendingPathComponent("opponents.tsv")
        loadLocked()
        if nextId <= all.count { nextId = all.count + 1 }
        loaded = true
    }

    /// 外部改了文件（比如从剪贴板导入）后重新读一遍
    public func reload() {
        lock.lock(); defer { lock.unlock() }
        all.removeAll()
        nextId = 1
        loadLocked()
        if nextId <= all.count { nextId = all.count + 1 }
    }

    func picURL(_ id: Int) -> URL? {
        return dir?.appendingPathComponent("o\(id).raw")
    }

    // MARK: - 认人

    public func match(_ feat: [Float]?) -> Opp? {
        lock.lock(); defer { lock.unlock() }
        guard let feat = feat else { return nil }
        var best: Opp? = nil
        var bs: Float = 0
        for o in all {
            let s = Seats.similarity(o.feat, feat)
            if s > bs { bs = s; best = o }
        }
        if let b = best, bs >= 0.90 { return b }
        return nil
    }

    @discardableResult
    public func matchOrCreate(_ feat: [Float]?, _ crop: RawImage?) -> Opp? {
        lock.lock(); defer { lock.unlock() }
        guard let feat = feat else { return nil }
        if let o = matchLocked(feat) {
            o.lastSeen = Date().timeIntervalSince1970 * 1000
            return o
        }
        let o = Opp()
        o.id = nextId
        nextId += 1
        o.feat = feat
        var mx: Float = 1e-6
        for v in feat { mx = max(mx, abs(v)) }
        o.featMax = mx
        o.firstSeen = Date().timeIntervalSince1970 * 1000
        o.lastSeen = o.firstSeen
        all.append(o)
        if let c = crop, let u = picURL(o.id) {
            try? c.encoded().write(to: u, options: .atomic)
        }
        saveLocked(force: true)
        return o
    }

    private func matchLocked(_ feat: [Float]) -> Opp? {
        var best: Opp? = nil
        var bs: Float = 0
        for o in all {
            let s = Seats.similarity(o.feat, feat)
            if s > bs { bs = s; best = o }
        }
        if let b = best, bs >= 0.90 { return b }
        return nil
    }

    public func rename(_ o: Opp?, _ name: String?) {
        lock.lock(); defer { lock.unlock() }
        guard let o = o, var nm = name else { return }
        nm = nm.trimmingCharacters(in: .whitespacesAndNewlines)
        if nm.isEmpty { return }
        if nm.count > 14 { nm = String(nm.prefix(14)) }
        o.label = nm
        saveLocked(force: true)
    }

    // MARK: - 记录

    public func record(_ o: Opp?, _ node: Int, _ jam: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard let o = o, node >= 0, node <= 2 else { return }
        o.n[node] += 1
        if jam { o.k[node] += 1 }
        o.lastSeen = Date().timeIntervalSince1970 * 1000
        saveLocked(force: false)
    }

    public func countHand(_ o: Opp?) {
        lock.lock(); defer { lock.unlock() }
        guard let o = o else { return }
        o.hands += 1
        saveLocked(force: false)
    }

    /// 按「每百手送出的 bb」降序，最差的最前
    public func ranking() -> [Opp] {
        lock.lock(); defer { lock.unlock() }
        let out = all.filter { $0.hands >= 3 }
        return out.sorted { a, b in
            if a.bb100() != b.bb100() { return a.bb100() > b.bb100() }
            return a.hands > b.hands
        }
    }

    public func allOpponents() -> [Opp] {
        lock.lock(); defer { lock.unlock() }
        return all
    }

    public var count: Int {
        lock.lock(); defer { lock.unlock() }
        return all.count
    }

    public func clear() {
        lock.lock(); defer { lock.unlock() }
        all.removeAll()
        nextId = 1
        if let d = dir, let fs = try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil) {
            for f in fs { try? FileManager.default.removeItem(at: f) }
        }
        saveLocked(force: true)
    }

    public func remove(_ o: Opp?) {
        lock.lock(); defer { lock.unlock() }
        guard let o = o else { return }
        all.removeAll { $0 === o }
        if let u = picURL(o.id) { try? FileManager.default.removeItem(at: u) }
        saveLocked(force: true)
    }

    // MARK: - 落盘

    private func saveLocked(force: Bool) {
        let now = Date().timeIntervalSince1970 * 1000
        if !force && now - lastSave < 3000 { return }
        lastSave = now
        guard let file = file else { return }
        var sb = "v2\n"
        for o in all {
            sb += "\(o.id)|\(o.label)|\(o.hands)|\(o.featMax)|\(Opponents.encFeat(o.feat, o.featMax))|\(Int(o.firstSeen))|"
            for i in 0..<3 {
                if i > 0 { sb += "," }
                sb += "\(o.n[i]):\(o.k[i])"
            }
            sb += "\n"
        }
        if let d = sb.data(using: .utf8) {
            try? d.write(to: file, options: .atomic)
        }
    }

    private func loadLocked() {
        guard let file = file, let d = try? Data(contentsOf: file),
              let text = String(data: d, encoding: .utf8) else { return }
        var lines = text.components(separatedBy: "\n")
        guard let head = lines.first, head.hasPrefix("v2") else { return }
        lines.removeFirst()
        for line in lines {
            if line.isEmpty { continue }
            let p = line.components(separatedBy: "|")
            if p.count < 7 { continue }
            let o = Opp()
            o.id = Int(p[0]) ?? 0
            o.label = p[1]
            o.hands = Int(p[2]) ?? 0
            o.featMax = Float(p[3]) ?? 1
            o.feat = Opponents.decFeat(p[4], o.featMax)
            o.firstSeen = Double(p[5]) ?? 0
            let ns = p[6].components(separatedBy: ",")
            for i in 0..<min(3, ns.count) {
                let ab = ns[i].components(separatedBy: ":")
                if ab.count != 2 { continue }
                o.n[i] = Int(ab[0]) ?? 0
                o.k[i] = Int(ab[1]) ?? 0
            }
            all.append(o)
            if o.id >= nextId { nextId = o.id + 1 }
        }
    }

    static func encFeat(_ f: [Float]?, _ mx: Float) -> String {
        guard let f = f else { return "" }
        var b = [UInt8](repeating: 0, count: f.count)
        for i in 0..<f.count {
            var q = Int((f[i] / mx * 110).rounded()) + 128
            if q < 0 { q = 0 }
            if q > 255 { q = 255 }
            b[i] = UInt8(q)
        }
        return Data(b).base64EncodedString()
    }

    static func decFeat(_ s: String, _ mx: Float) -> [Float]? {
        guard let d = Data(base64Encoded: s) else { return nil }
        let b = [UInt8](d)
        var f = [Float](repeating: 0, count: b.count)
        var n: Double = 0
        for i in 0..<b.count {
            f[i] = (Float(b[i]) - 128) / 110 * mx
            n += Double(f[i] * f[i])
        }
        n = sqrt(n) + 1e-9
        for i in 0..<f.count { f[i] /= Float(n) }
        return f
    }

    public func exportCsv() -> String {
        var sb = "排名,对手,手数,每100手EV(bb),诊断,早位机会,早位下手,小盲机会,小盲下手,面对全下次数,跟注次数\n"
        var r = 0
        for o in ranking() {
            r += 1
            sb += "\(r),\"\(o.display().replacingOccurrences(of: "\"", with: "'"))\",\(o.hands),"
            sb += String(format: "%.2f", -o.bb100())
            sb += ",\"\(Leak.verdict(o.hands, o.n, o.k))\""
            for i in 0..<3 { sb += ",\(o.n[i]),\(o.k[i])" }
            sb += "\n"
        }
        return sb
    }
}
