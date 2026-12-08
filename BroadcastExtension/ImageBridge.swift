// 录屏帧 -> Img。用 vImage 直接缩放到工作分辨率，
// 不逐像素手写循环（那样每帧要多花几十毫秒，手机直接烫）。

import Foundation
import CoreVideo
import Accelerate

enum ImageBridge {

    /// ReplayKit 给的是 BGRA，直接按 BGRA 标记，省掉一次通道交换
    static func toImg(_ pb: CVPixelBuffer, targetWidth: Int) -> Img? {
        let w = CVPixelBufferGetWidth(pb)
        let h = CVPixelBufferGetHeight(pb)
        if w < 64 || h < 64 { return nil }
        let stride = CVPixelBufferGetBytesPerRow(pb)

        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }

        let tw = max(64, targetWidth)
        let th = max(64, Int((Double(h) * Double(tw) / Double(w)).rounded()))

        var src = vImage_Buffer(data: base,
                                height: vImagePixelCount(h),
                                width: vImagePixelCount(w),
                                rowBytes: stride)
        var dstPx = [UInt8](repeating: 0, count: tw * th * 4)
        let ok = dstPx.withUnsafeMutableBytes { raw -> Bool in
            guard let p = raw.baseAddress else { return false }
            var dst = vImage_Buffer(data: p,
                                    height: vImagePixelCount(th),
                                    width: vImagePixelCount(tw),
                                    rowBytes: tw * 4)
            let e = vImageScale_ARGB8888(&src, &dst, nil, vImage_Flags(kvImageHighQualityResampling))
            return e == kvImageNoError
        }
        if !ok { return nil }
        return Img(w: tw, h: th, px: dstPx, bgra: true)
    }
}
