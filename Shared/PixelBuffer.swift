// 纯像素位图 + 连通域标注。
// 刻意不依赖 UIKit：这样整条识别链路可以在任何平台编译、用真实截图跑通，
// 上层的 UIImage <-> Img 转换由 App 侧负责。
//
// 像素格式固定 RGBA8888，行优先，无 padding。

import Foundation

public final class Img {
    public let w: Int
    public let h: Int
    public var px: [UInt8]
    /// 相机/录屏给的缓冲是 BGRA，直接标记避免每帧多一次通道交换
    public var bgra: Bool

    public init(w: Int, h: Int, bgra: Bool = false) {
        self.w = max(1, w)
        self.h = max(1, h)
        self.bgra = bgra
        self.px = [UInt8](repeating: 0, count: self.w * self.h * 4)
    }

    public init(w: Int, h: Int, px: [UInt8], bgra: Bool = false) {
        self.w = max(1, w)
        self.h = max(1, h)
        self.bgra = bgra
        let need = self.w * self.h * 4
        if px.count == need {
            self.px = px
        } else {
            var a = [UInt8](repeating: 0, count: need)
            let n = min(need, px.count)
            for i in 0..<n { a[i] = px[i] }
            self.px = a
        }
    }

    @inline(__always) public func red(_ x: Int, _ y: Int) -> Int {
        Int(px[(y * w + x) * 4 + (bgra ? 2 : 0)])
    }
    @inline(__always) public func green(_ x: Int, _ y: Int) -> Int {
        Int(px[(y * w + x) * 4 + 1])
    }
    @inline(__always) public func blue(_ x: Int, _ y: Int) -> Int {
        Int(px[(y * w + x) * 4 + (bgra ? 0 : 2)])
    }
    /// BT.601 亮度
    @inline(__always) public func gray(_ x: Int, _ y: Int) -> Int {
        let i = (y * w + x) * 4
        let r = Int(px[i + (bgra ? 2 : 0)])
        let g = Int(px[i + 1])
        let b = Int(px[i + (bgra ? 0 : 2)])
        return (r * 30 + g * 59 + b * 11) / 100
    }

    /// 复制一块区域，越界部分裁掉
    public func crop(_ x0: Int, _ y0: Int, _ cw: Int, _ ch: Int) -> Img {
        let sx = max(0, x0), sy = max(0, y0)
        let ex = min(w, x0 + cw), ey = min(h, y0 + ch)
        let nw = max(1, ex - sx), nh = max(1, ey - sy)
        let out = Img(w: nw, h: nh, bgra: bgra)
        if ex <= sx || ey <= sy { return out }
        for y in 0..<nh {
            let srow = ((sy + y) * w + sx) * 4
            let drow = (y * nw) * 4
            for i in 0..<(nw * 4) { out.px[drow + i] = px[srow + i] }
        }
        return out
    }

    /// 面积平均缩放，只缩到指定宽度
    public func scaled(toWidth tw: Int) -> Img {
        let th = max(1, Int((Double(h) * Double(tw) / Double(w)).rounded()))
        if tw == w && th == h { return self }
        let out = Img(w: tw, h: th, bgra: bgra)
        let xr = Double(w) / Double(tw)
        let yr = Double(h) / Double(th)
        for oy in 0..<th {
            let sy0 = Int(Double(oy) * yr)
            var sy1 = Int(Double(oy + 1) * yr)
            if sy1 <= sy0 { sy1 = sy0 + 1 }
            if sy1 > h { sy1 = h }
            for ox in 0..<tw {
                let sx0 = Int(Double(ox) * xr)
                var sx1 = Int(Double(ox + 1) * xr)
                if sx1 <= sx0 { sx1 = sx0 + 1 }
                if sx1 > w { sx1 = w }
                var sr = 0, sg = 0, sb = 0, n = 0
                for yy in sy0..<sy1 {
                    let row = yy * w
                    for xx in sx0..<sx1 {
                        let i = (row + xx) * 4
                        sr += Int(px[i]); sg += Int(px[i + 1]); sb += Int(px[i + 2])
                        n += 1
                    }
                }
                let d = (oy * tw + ox) * 4
                if n > 0 {
                    out.px[d] = UInt8(clamping: sr / n)
                    out.px[d + 1] = UInt8(clamping: sg / n)
                    out.px[d + 2] = UInt8(clamping: sb / n)
                }
                out.px[d + 3] = 255
            }
        }
        return out
    }

    /// 把灰度矩阵写成 RGBA（调试用）
    public func setGray(_ x: Int, _ y: Int, _ v: Int) {
        guard x >= 0, y >= 0, x < w, y < h else { return }
        let i = (y * w + x) * 4
        let b = UInt8(clamping: v)
        px[i] = b; px[i + 1] = b; px[i + 2] = b; px[i + 3] = 255
    }
}

/// 一个连通域的外接矩形与面积
public struct Blob {
    public var x: Int
    public var y: Int
    public var w: Int
    public var h: Int
    public var area: Int
    public init(x: Int, y: Int, w: Int, h: Int, area: Int) {
        self.x = x; self.y = y; self.w = w; self.h = h; self.area = area
    }
    public var right: Int { x + w }
    public var bottom: Int { y + h }
}

public enum CC {
    /// 4 邻域连通域标注。mask 尺寸必须 >= w*h。
    /// 过滤条件放在这里，避免把整屏噪声都返回出去。
    public static func label(_ mask: [Bool], w: Int, h: Int, yStart: Int = 0,
                             minW: Int = 1, maxW: Int = Int.max,
                             minH: Int = 1, maxH: Int = Int.max,
                             minArea: Int = 1, fillRatio: Double = 0) -> [Blob] {
        var out: [Blob] = []
        if w <= 0 || h <= 0 || mask.count < w * h { return out }
        var visited = [Bool](repeating: false, count: w * h)
        var stack = [Int](repeating: 0, count: w * h)
        let ys = max(0, yStart)

        for y in ys..<h {
            let row = y * w
            for x in 0..<w {
                let idx = row + x
                if !mask[idx] || visited[idx] { continue }
                var sp = 0
                stack[sp] = idx; sp += 1
                visited[idx] = true
                var minX = x, maxX = x, minY = y, maxY = y, area = 0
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
                    if pxx > 0 {
                        let q = p - 1
                        if mask[q] && !visited[q] { visited[q] = true; stack[sp] = q; sp += 1 }
                    }
                    if pxx < w - 1 {
                        let q = p + 1
                        if mask[q] && !visited[q] { visited[q] = true; stack[sp] = q; sp += 1 }
                    }
                    if py > 0 {
                        let q = p - w
                        if mask[q] && !visited[q] { visited[q] = true; stack[sp] = q; sp += 1 }
                    }
                    if py < h - 1 {
                        let q = p + w
                        if mask[q] && !visited[q] { visited[q] = true; stack[sp] = q; sp += 1 }
                    }
                }
                let bw = maxX - minX + 1
                let bh = maxY - minY + 1
                if bw < minW || bw > maxW { continue }
                if bh < minH || bh > maxH { continue }
                if area < minArea { continue }
                if fillRatio > 0 && Double(area) < Double(bw * bh) * fillRatio { continue }
                out.append(Blob(x: minX, y: minY, w: bw, h: bh, area: area))
            }
        }
        return out
    }
}

/// 原始像素的简单封装，用来存昵称小图（避免依赖 PNG 编解码，跨平台可测）
public struct RawImage {
    public var w: Int
    public var h: Int
    public var px: [UInt8]
    public init(w: Int, h: Int, px: [UInt8]) { self.w = w; self.h = h; self.px = px }
    public init(_ img: Img) {
        self.w = img.w
        self.h = img.h
        self.px = img.px
    }
    public func toImg() -> Img { return Img(w: w, h: h, px: px) }

    /// 序列化：8 字节头（小端 w,h）+ RGBA
    public func encoded() -> Data {
        var d = Data()
        var ww = UInt32(w).littleEndian
        var hh = UInt32(h).littleEndian
        withUnsafeBytes(of: &ww) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: &hh) { d.append(contentsOf: $0) }
        d.append(contentsOf: px)
        return d
    }

    public static func decode(_ d: Data) -> RawImage? {
        guard d.count >= 8 else { return nil }
        var ww: UInt32 = 0
        var hh: UInt32 = 0
        _ = withUnsafeMutableBytes(of: &ww) { d.copyBytes(to: $0, from: 0..<4) }
        _ = withUnsafeMutableBytes(of: &hh) { d.copyBytes(to: $0, from: 4..<8) }
        let w = Int(UInt32(littleEndian: ww))
        let h = Int(UInt32(littleEndian: hh))
        guard w > 0, h > 0, w < 4000, h < 4000 else { return nil }
        guard d.count >= 8 + w * h * 4 else { return nil }
        let start = d.startIndex + 8
        let px = [UInt8](d[start..<d.index(start, offsetBy: w * h * 4)])
        return RawImage(w: w, h: h, px: px)
    }
}
