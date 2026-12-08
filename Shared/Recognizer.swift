// 截屏识别：我的两张手牌 + 我的筹码数 + 底池量级。
// 四色牌（♠黑 ♥红 ♦蓝 ♣绿），花色零歧义，只需认牌角 rank 字形。
//
// 全部基于 Img（RGBA 字节数组），不碰 UIKit —— 所以能在桌面上用真实截图跑验证。

import Foundation

public struct Box {
    public var x: Int
    public var y: Int
    public var w: Int
    public var h: Int
    public init(x: Int, y: Int, w: Int, h: Int) {
        self.x = x; self.y = y; self.w = w; self.h = h
    }
    public var right: Int { return x + w }
    public var bottom: Int { return y + h }
    public var cx: Int { return x + w / 2 }
    public var cy: Int { return y + h / 2 }
}

public final class Recognizer {

    public static let S = 32
    static let WORK_W = 420
    static let MIN_CONF: Float = 0.45

    public struct Result {
        public var card1 = -1
        public var card2 = -1
        public var conf1: Float = 0
        public var conf2: Float = 0
        public var chips = -1          // 32 / 30 / 28 / 0 / -1 未知
        public var potLevel = -1       // 已全下人数档 0/1/2/3
        public var pos = -1
        public var scenHint = -3       // -3 未知 / -2 无需行动 / 0-8 决策点
        public var cardsFound = false
        public var note = ""
        public var box1: Box?
        public var box2: Box?
        public init() {}
        public var ok: Bool { return Cards.valid(card1) && Cards.valid(card2) }
    }

    private var tplLabel: [String] = []
    private var tplFeat: [[Float]] = []

    public init() {}

    // MARK: - 模板

    /// tpl_rank.bin: 4 字节魔数 + 1 字节版本 + 1 字节条数，
    /// 之后每条 = 1 字节标签长度 + 标签 + 32*32 灰度
    @discardableResult
    public func loadTemplates(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        guard bytes.count > 6 else { return false }
        var i = 5
        let n = Int(bytes[i]); i += 1
        var labels: [String] = []
        var feats: [[Float]] = []
        let s = Recognizer.S
        let need = s * s
        for _ in 0..<n {
            guard i < bytes.count else { break }
            let len = Int(bytes[i]); i += 1
            guard i + len + need <= bytes.count else { break }
            let lb = String(bytes: bytes[i..<(i + len)], encoding: .ascii) ?? "?"
            i += len
            var f = [Float](repeating: 0, count: need)
            for k in 0..<need { f[k] = Float(bytes[i + k]) / 255.0 }
            i += need
            labels.append(lb)
            feats.append(Recognizer.normalise(f))
        }
        tplLabel = labels
        tplFeat = feats
        return !labels.isEmpty
    }

    public var templateCount: Int { return tplLabel.count }

    /// 去均值 + L2 归一化
    static func normalise(_ src: [Float]) -> [Float] {
        var f = src
        let n = f.count
        if n == 0 { return f }
        var mean: Float = 0
        for v in f { mean += v }
        mean /= Float(n)
        var norm: Float = 0
        for k in 0..<n {
            f[k] -= mean
            norm += f[k] * f[k]
        }
        norm = sqrt(norm) + 1e-9
        for k in 0..<n { f[k] /= norm }
        return f
    }

    // MARK: - 入口

    public func read(_ src: Img) -> Result {
        var r = Result()
        let W = src.w, H = src.h
        if W < 40 || H < 40 { return r }

        let tw = Recognizer.WORK_W
        let small = src.scaled(toWidth: tw)
        let sc = Float(W) / Float(tw)
        var boxes = findCards(small, sc: sc)
        if boxes.isEmpty { return r }

        boxes.sort { $0.bottom > $1.bottom }
        var a = boxes[0]
        var b: Box? = boxes.count > 1 ? boxes[1] : nil
        if let bb = b, bb.y < a.y {
            let t = a; a = bb; b = t
        }

        let ca = readCard(src, a)
        r.card1 = ca.card; r.conf1 = ca.conf; r.box1 = a; r.note = ca.note
        if let bb = b {
            let cb = readCard(src, bb)
            r.card2 = cb.card; r.conf2 = cb.conf; r.box2 = bb
        }
        r.cardsFound = Cards.valid(r.card1) || Cards.valid(r.card2)
        r.chips = readChips(src, a, b)
        r.potLevel = readPot(src)
        r.pos = Recognizer.posOfChips(r.chips)
        return r
    }

    public static func posOfChips(_ chips: Int) -> Int {
        if chips == 30 { return Position.sb }
        if chips == 28 { return Position.bb }
        return -1
    }

    // MARK: - 找牌

    private func findCards(_ bmp: Img, sc: Float) -> [Box] {
        let w = bmp.w, h = bmp.h
        var mask = [Bool](repeating: false, count: w * h)
        let yTop = Int(Double(h) * 0.30)
        let xLimit = Int(Double(w) * 0.72)
        for y in yTop..<h {
            let row = y * w
            for x in 0..<xLimit {
                let r = bmp.red(x, y), g = bmp.green(x, y), b = bmp.blue(x, y)
                if r > 190 && g > 190 && b > 190
                    && abs(r - g) < 32 && abs(g - b) < 32 && abs(r - b) < 32 {
                    mask[row + x] = true
                }
            }
        }

        let blobs = CC.label(mask, w: w, h: h, yStart: yTop)

        var cand: [Box] = []
        let minH = Double(h) * 0.030
        let maxH = Double(h) * 0.16
        for s in blobs {
            let ch = Double(s.h), cw = Double(s.w)
            if ch < minH || ch > maxH { continue }
            let ar = cw / ch
            if ar < 0.55 || ar > 2.0 { continue }
            if Double(s.area) < cw * ch * 0.55 { continue }
            if Double(s.x) > Double(w) * 0.66 { continue }
            let bx = Int(Double(s.x) * Double(sc))
            let by = Int(Double(s.y) * Double(sc))
            let br = Int(Double(s.x + s.w) * Double(sc))
            let bb = Int(Double(s.y + s.h) * Double(sc))
            cand.append(Box(x: bx, y: by, w: br - bx, h: bb - by))
        }
        cand.sort { $0.bottom > $1.bottom }

        var res: [Box] = []
        for r in cand {
            let ar = Float(r.w) / Float(max(1, r.h))
            if ar > 1.05 {
                // 两张牌黏在一起，从中间劈开
                let half = r.w / 2
                res.append(Box(x: r.x, y: r.y, w: half, h: r.h))
                res.append(Box(x: r.x + half, y: r.y, w: r.w - half, h: r.h))
            } else {
                res.append(r)
            }
            if res.count >= 2 { break }
        }
        return res
    }

    // MARK: - 单张牌

    struct CardRead {
        var card = -1
        var conf: Float = 0
        var note = ""
    }

    private func readCard(_ src: Img, _ box: Box) -> CardRead {
        var out = CardRead()
        let x0 = max(0, box.x), y0 = max(0, box.y)
        let x1 = min(src.w, box.right), y1 = min(src.h, box.bottom)
        let cw = x1 - x0, ch = y1 - y0
        if cw < 10 || ch < 10 { return out }

        let rx0 = x0 + Int(Double(cw) * 0.05)
        let rx1 = x0 + Int(Double(cw) * 0.82)
        let ry0 = y0 + Int(Double(ch) * 0.04)
        let ry1 = y0 + Int(Double(ch) * 0.62)

        guard let mask = rankMask(src, rx0, ry0, rx1, ry1) else {
            out.note = "无字形"
            return out
        }
        if tplFeat.isEmpty {
            out.note = "模板未载入"
            return out
        }

        var f = [Float](repeating: 0, count: mask.count)
        for k in 0..<mask.count { f[k] = Float(mask[k]) / 255.0 }
        f = Recognizer.normalise(f)

        var best: Float = -9, second: Float = -9
        var bi = -1
        for i in 0..<tplFeat.count {
            let t = tplFeat[i]
            var d: Float = 0
            for k in 0..<f.count { d += f[k] * t[k] }
            if d > best { second = best; best = d; bi = i }
            else if d > second { second = d }
        }
        if bi < 0 || best < Recognizer.MIN_CONF {
            out.note = String(format: "字%.2f", best)
            return out
        }
        guard let rank = Recognizer.rankOf(tplLabel[bi]) else { return out }
        let suit = readSuit(src, x0, y0, cw, ch)
        out.card = Cards.make(rank, suit)
        out.conf = best
        if best - second < 0.06 { out.note = "?" }
        return out
    }

    static func rankOf(_ label: String) -> Int? {
        if label == "10" { return 8 }
        for (i, c) in Cards.rankChar.enumerated() where c == label { return i }
        return nil
    }

    /// 牌角 rank -> 32x32 二值 mask（0 / 255），失败返回 nil
    private func rankMask(_ src: Img, _ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> [UInt8]? {
        let w = x1 - x0, h = y1 - y0
        if w < 8 || h < 8 { return nil }
        var ink = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                ink[y * w + x] = src.gray(x0 + x, y0 + y) < 150
            }
        }
        let blobs = CC.label(ink, w: w, h: h)
        var cand: [Blob] = []
        for s in blobs {
            if Double(s.h) < Double(h) * 0.28 { continue }
            let ar = Double(s.w) / Double(s.h)
            if ar < 0.15 || ar > 1.60 { continue }
            if Double(s.area) < Double(s.w * s.h) * 0.28 { continue }
            cand.append(s)
        }
        if cand.isEmpty { return nil }
        cand.sort { p, q in
            if p.y != q.y { return p.y < q.y }
            return p.x < q.x
        }

        var bx = cand[0].x, by = cand[0].y, bw = cand[0].w, bh = cand[0].h

        // 合并紧邻的同高字符（"10"）
        for _ in 0..<3 {
            var merged = false
            for c in cand {
                if c.x == bx && c.y == by { continue }
                let ov = min(by + bh, c.y + c.h) - max(by, c.y)
                if Float(ov) < 0.7 * Float(min(bh, c.h)) { continue }
                let gap = c.x - (bx + bw)
                if gap > 0 && gap < Int(Double(bw) * 0.7) && abs(c.h - bh) < Int(Double(bh) * 0.45) {
                    let nx = min(bx, c.x)
                    let nw = max(bx + bw, c.x + c.w) - nx
                    let ny = min(by, c.y)
                    let nh = max(by + bh, c.y + c.h) - ny
                    bx = nx; bw = nw; by = ny; bh = nh
                    merged = true
                    break
                }
            }
            if !merged { break }
        }

        let S = Recognizer.S
        var out = [UInt8](repeating: 0, count: S * S)
        for oy in 0..<S {
            var sy = by + Int((Double(oy) + 0.5) * Double(bh) / Double(S))
            if sy >= by + bh { sy = by + bh - 1 }
            if sy < 0 { sy = 0 }
            for ox in 0..<S {
                var sx = bx + Int((Double(ox) + 0.5) * Double(bw) / Double(S))
                if sx >= bx + bw { sx = bx + bw - 1 }
                if sx < 0 { sx = 0 }
                out[oy * S + ox] = ink[sy * w + sx] ? 255 : 0
            }
        }
        return out
    }

    /// 花色：优先看牌下方的大花色，取不到颜色时回退到角标区域
    private func readSuit(_ src: Img, _ x0: Int, _ y0: Int, _ cw: Int, _ ch: Int) -> Int {
        if let s = suitIn(src, x0, y0, cw, ch, 0.10, 0.55, 0.62, 0.96), s >= 0 { return s }
        if let s = suitIn(src, x0, y0, cw, ch, 0.04, 0.55, 0.06, 0.45), s >= 0 { return s }
        return 0
    }

    private func suitIn(_ src: Img, _ x0: Int, _ y0: Int, _ cw: Int, _ ch: Int,
                        _ fx0: Double, _ fx1: Double, _ fy0: Double, _ fy1: Double) -> Int? {
        var ax0 = x0 + Int(Double(cw) * fx0)
        var ax1 = x0 + Int(Double(cw) * fx1)
        var ay0 = y0 + Int(Double(ch) * fy0)
        var ay1 = y0 + Int(Double(ch) * fy1)
        ax0 = max(0, ax0); ay0 = max(0, ay0)
        ax1 = min(src.w, ax1); ay1 = min(src.h, ay1)
        let w = ax1 - ax0, h = ay1 - ay0
        if w < 4 || h < 4 { return nil }
        var red = 0, blue = 0, green = 0, black = 0
        for y in ay0..<ay1 {
            for x in ax0..<ax1 {
                let r = src.red(x, y), g = src.green(x, y), b = src.blue(x, y)
                if r > 200 && g > 200 && b > 200 { continue }
                if r > 110 && r > g + 35 && r > b + 35 { red += 1 }
                else if b > 90 && b > r + 25 && b > g + 10 { blue += 1 }
                else if g > 80 && g > r + 15 && g > b + 15 { green += 1 }
                else if r < 110 && g < 110 && b < 110 { black += 1 }
            }
        }
        let m = max(max(red, blue), max(green, black))
        if m < 12 { return nil }
        if m == red { return 1 }
        if m == blue { return 2 }
        if m == green { return 3 }
        return 0
    }

    // MARK: - 筹码

    /// 只可能是 32/30/28/0，看末位数字的孔洞数：2->0孔 0->1孔 8->2孔
    private func readChips(_ src: Img, _ a: Box, _ b: Box?) -> Int {
        let H = src.h, W = src.w
        var left = a.x, right = a.right
        if let b = b {
            left = min(a.x, b.x)
            right = max(a.right, b.right)
        }
        let cx = (left + right) / 2
        let top = a.bottom
        let halfW = Int(Double(a.w) * 1.6)
        let y0 = min(H - 1, top + Int(Double(a.h) * 0.05))
        let y1 = min(H, top + Int(Double(a.h) * 0.90))
        let x0 = max(0, cx - halfW)
        let x1 = min(W, cx + halfW)
        let w = x1 - x0, h = y1 - y0
        if w < 10 || h < 8 { return -1 }

        var white = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                white[y * w + x] = src.red(x0 + x, y0 + y) > 200
                    && src.green(x0 + x, y0 + y) > 200
                    && src.blue(x0 + x, y0 + y) > 200
            }
        }
        let blobs = CC.label(white, w: w, h: h)

        var chars: [Blob] = []
        for s in blobs {
            if Double(s.h) < Double(h) * 0.10 || Double(s.h) > Double(h) * 0.55 { continue }
            let ar = Double(s.w) / Double(s.h)
            if ar < 0.25 || ar > 1.1 { continue }
            if s.area < 20 { continue }
            chars.append(s)
        }
        if chars.isEmpty { return -1 }

        if chars.count == 1 {
            // 只剩一位数字 = 筹码 0（全下）
            let c = chars[0]
            let kk = Double(W) / 750.0
            if Double(c.w) <= 17 * kk && Double(c.h) >= 13 * kk && Double(c.area) >= 40 * kk * kk {
                return 0
            }
            return -1
        }
        chars.sort { $0.x < $1.x }
        let c1 = chars[0]
        var c2: Blob? = nil
        for i in 1..<chars.count {
            if abs(chars[i].h - c1.h) <= Int(Double(c1.h) * 0.35) { c2 = chars[i]; break }
        }
        guard let last = c2 else { return -1 }

        let holes = countHoles(w, h, white, last)
        if holes == 2 { return 28 }
        if holes == 1 { return 30 }
        if holes == 0 { return 32 }
        return -1
    }

    /// 数字内部封闭白洞数：2->0 孔，0->1 孔，8->2 孔
    func countHoles(_ w: Int, _ h: Int, _ fg: [Bool], _ box: Blob) -> Int {
        let x0 = box.x, y0 = box.y
        let bw = box.w, bh = box.h
        if bw < 4 || bh < 4 { return -1 }
        var bg = [Bool](repeating: false, count: bw * bh)
        for y in 0..<bh {
            for x in 0..<bw {
                bg[y * bw + x] = !fg[(y0 + y) * w + (x0 + x)]
            }
        }
        let blobs = CC.label(bg, w: bw, h: bh)
        var holes = 0
        for s in blobs {
            if s.area < 2 { continue }
            if s.x <= 0 || s.y <= 0 || s.right >= bw || s.bottom >= bh { continue }
            holes += 1
        }
        return holes
    }

    // MARK: - 底池

    /// 底池数字位数 -> 已全下人数档
    private func readPot(_ src: Img) -> Int {
        let W = src.w, H = src.h
        let x0 = Int(Double(W) * 0.28), x1 = Int(Double(W) * 0.72)
        let y0 = Int(Double(H) * 0.325), y1 = Int(Double(H) * 0.425)
        let w = x1 - x0, h = y1 - y0
        if w < 20 || h < 10 { return -1 }
        var white = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let r = src.red(x0 + x, y0 + y)
                let g = src.green(x0 + x, y0 + y)
                let b = src.blue(x0 + x, y0 + y)
                white[y * w + x] = r > 210 && g > 205 && b > 195
            }
        }
        let blobs = CC.label(white, w: w, h: h)
        var n = 0
        for s in blobs {
            if Double(s.h) < Double(h) * 0.15 || Double(s.h) > Double(h) * 0.85 { continue }
            if Double(s.w) < Double(h) * 0.06 { continue }
            if Double(s.w) > Double(s.h) * 0.95 { continue }
            if s.area < 15 { continue }
            n += 1
        }
        if n <= 0 { return -1 }
        if n == 1 { return 0 }
        if n == 2 { return 1 }
        return 3
    }
}
