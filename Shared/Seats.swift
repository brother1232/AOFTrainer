// 座位牌位检测：找到桌面上每个「昵称 + 筹码」的牌位，读筹码数，抽昵称指纹。
//
// 不做 OCR：同一昵称在任何一手、任何一局里的渲染都完全一致，
// 所以用 96x24 归一化灰度做指纹就足以认人（同人 ~1.00，不同人 < 0.6）。
// 昵称小图会一起存下来，界面上直接显示，和游戏里长得一模一样。
//
// 筹码只有 32 / 30 / 28 / 0 四种取值，用「末位数字的孔洞数」判读：
// 2 -> 0 孔、0 -> 1 孔、8 -> 2 孔。比 OCR 稳得多。

import Foundation

public final class Seat {
    public var name = Box(x: 0, y: 0, w: 0, h: 0)
    public var chips = -1          // 32 / 30 / 28 / 0 / -1 未知
    public var feat: [Float]?
    public var cx: Float = 0
    public var cy: Float = 0
    public var crop: RawImage?
    public var isMine = false
    public init() {}
}

public struct SeatFrame {
    public var seats: [Seat] = []
    public init() {}
}

public final class Seats {

    public static let REF_W: Float = 750
    static let FW = 96
    static let FH = 24

    /// 记住「我的昵称」长什么样，手牌没认到时也能把自己排除掉
    public static var mineFeat: [Float]?

    public init() {}

    public func detect(_ src: Img, myCards: Box?) -> SeatFrame {
        var out = SeatFrame()
        let W = src.w, H = src.h
        let k = Float(W) / Seats.REF_W

        // 只扫桌面区域，跳过顶部奖池和底部按钮
        let y0 = Int(Float(H) * 0.165)
        let y1 = Int(Float(H) * 0.985)
        let w = W, h = y1 - y0
        if w < 80 || h < 80 { return out }

        var bright = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let r = src.red(x, y0 + y)
                let g = src.green(x, y0 + y)
                let b = src.blue(x, y0 + y)
                bright[y * w + x] = min(r, min(g, b)) > 188
            }
        }

        let blobs = CC.label(bright, w: w, h: h,
                             minW: Int(3 * k), maxW: Int(200 * k),
                             minH: Int(9 * k), maxH: Int(30 * k),
                             minArea: Int(14 * k * k), fillRatio: 0.10)
        let lines = mergeLines(blobs, k: k)

        // 牌位 = 上面一行昵称 + 下面一行（筹码或「一对/高牌」这类状态）
        var plates: [Seat] = []
        for i in 0..<lines.count {
            let a = lines[i]
            let nw = a.w, nh = a.h
            if Float(nh) < 12 * k || Float(nh) > 27 * k { continue }
            if Float(nw) < 20 * k || Float(nw) > 320 * k { continue }
            if Float(nw) < Float(nh) * 0.9 { continue }      // 太窄，不像昵称

            var below: Blob? = nil
            for j in 0..<lines.count {
                if j == i { continue }
                let b = lines[j]
                let gap = b.y - (a.y + nh)
                if Float(gap) < 2 * k || Float(gap) > 30 * k { continue }
                if Float(b.h) < 9 * k || Float(b.h) > 26 * k { continue }
                let ov = Seats.overlap(a.x, a.x + nw, b.x, b.x + b.w)
                if Float(ov) < 0.45 * Float(min(nw, b.w)) { continue }
                if Float(b.w) > Float(nw) + 20 * k { continue }
                if below == nil || b.y < below!.y { below = b }
            }
            guard let bl = below else { continue }

            // 昵称行上方不该紧贴另一行文字（那样它是第二行）
            var hasAbove = false
            for j in 0..<lines.count {
                if j == i { continue }
                let b = lines[j]
                let gap = a.y - (b.y + b.h)
                if gap < 0 || Float(gap) > 12 * k { continue }
                if Float(Seats.overlap(a.x, a.x + nw, b.x, b.x + b.w)) > 0.4 * Float(min(nw, b.w)) {
                    hasAbove = true
                    break
                }
            }
            if hasAbove { continue }

            let s = Seat()
            s.name = Box(x: a.x, y: a.y + y0, w: nw, h: nh)
            s.cx = Float(s.name.cx)
            s.cy = Float(s.name.cy)
            if s.cy > Float(H) * 0.945 { continue }      // 底部按钮区，不是座位
            s.chips = Seats.readStack(src, Box(x: bl.x, y: bl.y + y0, w: bl.w, h: bl.h), k: k)
            plates.append(s)
        }

        dedupe(&plates)
        for s in plates {
            s.feat = Seats.feature(src, s.name)
            s.crop = Seats.crop(src, s.name)
            s.isMine = false
            if let mc = myCards {
                let dx = s.cx - Float(mc.cx)
                let dy = s.cy - Float(mc.cy)
                if abs(dx) < Float(mc.w) * 1.8 && abs(dy) < Float(mc.h) * 1.9 {
                    s.isMine = true
                    Seats.mineFeat = s.feat
                }
            }
            if !s.isMine, let mf = Seats.mineFeat, let f = s.feat,
               Seats.similarity(mf, f) > 0.88 {
                s.isMine = true        // 跟自己昵称长得一样，肯定是我
            }
            out.seats.append(s)
        }
        return out
    }

    @inline(__always) static func overlap(_ a0: Int, _ a1: Int, _ b0: Int, _ b1: Int) -> Int {
        let lo = max(a0, b0), hi = min(a1, b1)
        return hi - lo
    }

    // MARK: - 行合并

    /// 同一行的字符合并成一行字
    func mergeLines(_ blobs: [Blob], k: Float) -> [Blob] {
        let gap = Int(12 * k)
        var lines: [Blob] = []
        let src = blobs.sorted { p, q in
            if p.y != q.y { return p.y < q.y }
            return p.x < q.x
        }
        for b in src {
            var hit = -1
            for (i, L) in lines.enumerated() {
                let ov = min(L.y + L.h, b.y + b.h) - max(L.y, b.y)
                if Float(ov) < 0.55 * Float(min(L.h, b.h)) { continue }
                if b.x > L.x + L.w + gap { continue }
                if L.x > b.x + b.w + gap { continue }
                hit = i
                break
            }
            if hit < 0 {
                lines.append(Blob(x: b.x, y: b.y, w: b.w, h: b.h, area: b.area))
            } else {
                var L = lines[hit]
                let x0 = min(L.x, b.x)
                let x1 = max(L.x + L.w, b.x + b.w)
                let y0 = min(L.y, b.y)
                let y1 = max(L.y + L.h, b.y + b.h)
                L = Blob(x: x0, y: y0, w: x1 - x0, h: y1 - y0, area: L.area + b.area)
                lines[hit] = L
            }
        }
        var changed = true
        while changed {
            changed = false
            if lines.count < 2 { break }
            outer: for i in 0..<lines.count {
                for j in (i + 1)..<lines.count {
                    let a = lines[i], b = lines[j]
                    let ov = min(a.y + a.h, b.y + b.h) - max(a.y, b.y)
                    if Float(ov) < 0.55 * Float(min(a.h, b.h)) { continue }
                    if a.x > b.x + b.w + gap || b.x > a.x + a.w + gap { continue }
                    let x0 = min(a.x, b.x)
                    let x1 = max(a.x + a.w, b.x + b.w)
                    let y0 = min(a.y, b.y)
                    let y1 = max(a.y + a.h, b.y + b.h)
                    lines[i] = Blob(x: x0, y: y0, w: x1 - x0, h: y1 - y0, area: a.area + b.area)
                    lines.remove(at: j)
                    changed = true
                    break outer
                }
            }
        }
        return lines
    }

    func dedupe(_ ps: inout [Seat]) {
        var i = ps.count - 1
        while i >= 0 {
            let a = ps[i].name
            var dup = false
            for j in 0..<i {
                let b = ps[j].name
                if !(a.right < b.x - 4 || b.right < a.x - 4 ||
                     a.bottom < b.y - 4 || b.bottom < a.y - 4) {
                    dup = true
                    break
                }
            }
            if dup { ps.remove(at: i) }
            i -= 1
        }
    }

    // MARK: - 筹码

    /// 牌位第二行 -> 32 / 30 / 28 / 0；读不出返回 -1
    static func readStack(_ src: Img, _ r: Box, k: Float) -> Int {
        let W = src.w, H = src.h
        let pad = max(1, Int(2 * k))
        let x0 = max(0, r.x - pad), x1 = min(W, r.right + pad)
        let y0 = max(0, r.y - pad), y1 = min(H, r.bottom + pad)
        let w = x1 - x0, h = y1 - y0
        if w < 5 || h < 5 { return -1 }

        var fg = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let rr = src.red(x0 + x, y0 + y)
                let gg = src.green(x0 + x, y0 + y)
                let bb = src.blue(x0 + x, y0 + y)
                fg[y * w + x] = min(rr, min(gg, bb)) > 185
            }
        }

        var gl: [Blob] = []
        glyphs(fg, w: w, h: h, out: &gl)
        if gl.isEmpty { return -1 }
        var maxH = 0
        for g in gl { maxH = max(maxH, g.h) }
        var keep: [Blob] = []
        for g in gl where Float(g.h) >= Float(maxH) * 0.72 { keep.append(g) }
        if keep.count == 1 {
            let g = keep[0]
            let ar = Float(g.w) / Float(g.h)
            if ar < 1.05 { return 0 }            // 单个「0」= 筹码清零
            return chipsByHoles(countHoles(w, h, fg, g))
        }
        var last = keep[0]
        for g in keep where g.x > last.x { last = g }
        if Float(last.w) / Float(last.h) > 1.35 { return -1 }   // 不像单个数字
        return chipsByHoles(countHoles(w, h, fg, last))
    }

    @inline(__always) static func chipsByHoles(_ holes: Int) -> Int {
        if holes == 2 { return 28 }
        if holes == 1 { return 30 }
        if holes == 0 { return 32 }
        return -1
    }

    static func glyphs(_ fg: [Bool], w: Int, h: Int, out: inout [Blob]) {
        var visited = [Bool](repeating: false, count: w * h)
        var stack = [Int](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            if !fg[i] || visited[i] { continue }
            var sp = 0
            stack[sp] = i; sp += 1
            visited[i] = true
            var minX = i % w, maxX = minX, minY = i / w, maxY = minY, area = 0
            while sp > 0 {
                sp -= 1
                let p = stack[sp]
                let py = p / w
                let pxx = p - py * w
                area += 1
                if pxx < minX { minX = pxx }
                if pxx > maxX { maxX = pxx }
                if py < minY { minY = py }
                if py > maxY { maxY = py }
                if pxx > 0 { let q = p - 1; if fg[q] && !visited[q] { visited[q] = true; stack[sp] = q; sp += 1 } }
                if pxx < w - 1 { let q = p + 1; if fg[q] && !visited[q] { visited[q] = true; stack[sp] = q; sp += 1 } }
                if py > 0 { let q = p - w; if fg[q] && !visited[q] { visited[q] = true; stack[sp] = q; sp += 1 } }
                if py < h - 1 { let q = p + w; if fg[q] && !visited[q] { visited[q] = true; stack[sp] = q; sp += 1 } }
            }
            let bh = maxY - minY + 1, bw = maxX - minX + 1
            if area < 12 { continue }
            if Float(bh) < Float(h) * 0.35 { continue }      // 数字都很高
            if Float(bw) > Float(bh) * 2.2 { continue }
            out.append(Blob(x: minX, y: minY, w: bw, h: bh, area: area))
        }
    }

    /// 数字内部封闭白洞数：2->0 孔，0->1 孔，8->2 孔
    static func countHoles(_ w: Int, _ h: Int, _ fg: [Bool], _ box: Blob) -> Int {
        let x0 = box.x, y0 = box.y, bw = box.w, bh = box.h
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

    // MARK: - 指纹

    /// 昵称行 -> 96x24 归一化灰度指纹
    public static func feature(_ src: Img, _ r: Box) -> [Float]? {
        let W = src.w, H = src.h
        let pad = max(1, Int(1.5 * Float(W) / REF_W))
        let x0 = max(0, r.x - pad), x1 = min(W, r.right + pad)
        let y0 = max(0, r.y - pad), y1 = min(H, r.bottom + pad)
        let w = x1 - x0, h = y1 - y0
        if w < 8 || h < 5 { return nil }

        var f = [Float](repeating: 0, count: FW * FH)
        for oy in 0..<FH {
            let sy0 = oy * h / FH
            var sy1 = max(sy0 + 1, (oy + 1) * h / FH)
            if sy1 > h { sy1 = h }
            for ox in 0..<FW {
                let sx0 = ox * w / FW
                var sx1 = max(sx0 + 1, (ox + 1) * w / FW)
                if sx1 > w { sx1 = w }
                var sum = 0, n = 0
                for yy in sy0..<sy1 {
                    for xx in sx0..<sx1 {
                        sum += src.gray(x0 + xx, y0 + yy)
                        n += 1
                    }
                }
                f[oy * FW + ox] = n > 0 ? Float(sum) / Float(n) : 0
            }
        }
        // 用分位数拉伸，抗「弃牌变灰」和轻微曝光差异
        let sorted = f.sorted()
        let lo = sorted[max(0, Int(Float(sorted.count) * 0.03))]
        let hi = sorted[min(sorted.count - 1, Int(Float(sorted.count) * 0.97))]
        let span = max(8, hi - lo)
        var mean: Float = 0
        for i in 0..<f.count {
            f[i] = (f[i] - lo) / span
            if f[i] < 0 { f[i] = 0 }
            if f[i] > 1 { f[i] = 1 }
            mean += f[i]
        }
        mean /= Float(f.count)
        var norm: Float = 0
        for i in 0..<f.count {
            f[i] -= mean
            norm += f[i] * f[i]
        }
        norm = sqrt(norm) + 1e-9
        for i in 0..<f.count { f[i] /= norm }
        return f
    }

    /// 昵称小图（原生分辨率，供界面显示）
    public static func crop(_ src: Img, _ r: Box) -> RawImage? {
        let W = src.w, H = src.h
        let pad = max(1, Int(2 * Float(W) / REF_W))
        let x0 = max(0, r.x - pad), x1 = min(W, r.right + pad)
        let y0 = max(0, r.y - pad), y1 = min(H, r.bottom + pad)
        if x1 <= x0 || y1 <= y0 { return nil }
        return RawImage(src.crop(x0, y0, x1 - x0, y1 - y0))
    }

    public static func similarity(_ a: [Float]?, _ b: [Float]?) -> Float {
        guard let a = a, let b = b, a.count == b.count else { return -1 }
        var s: Float = 0
        for i in 0..<a.count { s += a[i] * b[i] }
        return s
    }
}
