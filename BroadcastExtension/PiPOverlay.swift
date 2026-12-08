// 画中画悬浮窗。
//
// iOS 不允许第三方 App 直接往别人界面上盖一个窗，唯一合规的常驻浮层就是画中画。
// 做法：自建 AVSampleBufferDisplayLayer，把「建议卡片」当视频帧喂进去，
// 再用 AVPictureInPictureController 把这个 layer 弹到系统级小窗。

import AVKit
import UIKit
import CoreMedia

final class PiPOverlay: NSObject,
                        AVPictureInPictureControllerDelegate,
                        AVPictureInPictureSampleBufferPlaybackDelegate {

    let displayLayer = AVSampleBufferDisplayLayer()

    private var pip: AVPictureInPictureController?
    private var pool: CVPixelBufferPool?
    private var playing = true
    private var wantVisible = false
    private var lastRender = 0.0

    // 修复：喂给 PiP 的帧，PTS 必须落在 playbackDelegate 给出的 timeRange 内。
    // 旧代码用 CMClockGetTime(host) 的绝对时间（几万秒），远超 timeRange，
    // layer 一直不可用，画中画就起不来。改成从 0 开始递增的相对时间。
    private var pts: CMTime = .zero
    private let timescale: Int32 = 600

    private let W = 480
    private let H = 270

    // MARK: - 启动

    func start() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            NSLog("AOF PiP: 设备不支持画中画")
            return
        }
        // 音频会话必须在创建 AVPictureInPictureController 之前激活
        let audio = AVAudioSession.sharedInstance()
        do {
            try audio.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
            try audio.setActive(true)
            NSLog("AOF PiP: 音频会话已激活")
        } catch {
            NSLog("AOF PiP: 音频会话失败 %@", error.localizedDescription)
        }

        displayLayer.frame = CGRect(x: 0, y: 0, width: W, height: H)
        displayLayer.videoGravity = .resize
        displayLayer.backgroundColor = UIColor.black.cgColor

        makePool()

        let src = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: displayLayer,
            playbackDelegate: self)
        let c = AVPictureInPictureController(contentSource: src)
        c.delegate = self
        c.canStartPictureInPictureAutomaticallyFromInline = true
        pip = c
        wantVisible = true
        pts = .zero

        // 修复：画中画要求 layer 里先有可显示的内容才能启动。
        // render 是异步的，这里到主线程同步画两帧，确保 enqueue 完成再启动。
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.drawNow(pos: "AOF 助手", hand: "正在等待牌局…",
                         action: "·", detail: "打开 WePoker 开始游戏", worst: "",
                         jam: false)
            self.drawNow(pos: "AOF 助手", hand: "正在等待牌局…",
                         action: "·", detail: "打开 WePoker 开始游戏", worst: "",
                         jam: false)
            // 修复：系统有时要等几帧才认可 layer，分级重试，最多约 6 秒。
            self.scheduleStart(after: 0.4, remaining: 6)
        }
    }

    private func scheduleStart(after delay: Double, remaining: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self = self, self.wantVisible, let c = self.pip else { return }
            if c.isPictureInPictureActive {
                NSLog("AOF PiP: 已激活")
                return
            }
            NSLog("AOF PiP: 尝试启动 %ld, layer=%@, ready=%d",
                  remaining, String(describing: self.displayLayer.status),
                  self.displayLayer.isReadyForDisplay ? 1 : 0)
            c.startPictureInPicture()
            if remaining > 1 {
                self.scheduleStart(after: 1.0, remaining: remaining - 1)
            }
        }
    }

    private func makePool() {
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: W,
            kCVPixelBufferHeightKey as String: H,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        let st = CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attrs as CFDictionary, &pool)
        NSLog("AOF PiP: pixel pool %ld", st)
    }

    // MARK: - 画一帧

    func render(pos: String, hand: String, action: String,
                detail: String, worst: String, jam: Bool, force: Bool = false) {
        let now = CACurrentMediaTime()
        if !force && now - lastRender < 0.18 { return }
        if pending && !force { return }
        lastRender = now
        pending = true
        // 文本绘制走主线程：UIKit 的文字绘制不是线程安全的
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.pending = false
            self.drawNow(pos: pos, hand: hand, action: action,
                         detail: detail, worst: worst, jam: jam)
        }
    }

    private var pending = false

    private func drawNow(pos: String, hand: String, action: String,
                         detail: String, worst: String, jam: Bool) {
        guard let pool = pool else { return }
        var out: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &out) == kCVReturnSuccess,
              let pb = out else { return }

        CVPixelBufferLockBaseAddress(pb, [])
        let stride = CVPixelBufferGetBytesPerRow(pb)
        if let base = CVPixelBufferGetBaseAddress(pb) {
            let cs = CGColorSpaceCreateDeviceRGB()
            let info = CGImageAlphaInfo.premultipliedFirst.rawValue
                | CGBitmapInfo.byteOrder32Little.rawValue
            if let ctx = CGContext(data: base, width: W, height: H,
                                   bitsPerComponent: 8, bytesPerRow: stride,
                                   space: cs, bitmapInfo: info) {
                draw(ctx, pos: pos, hand: hand, action: action,
                     detail: detail, worst: worst, jam: jam)
            }
        }
        CVPixelBufferUnlockBaseAddress(pb, [])

        enqueue(pb)
    }

    private func draw(_ ctx: CGContext, pos: String, hand: String,
                      action: String, detail: String, worst: String, jam: Bool) {
        let bg = UIColor(red: 13 / 255, green: 17 / 255, blue: 23 / 255, alpha: 1)
        ctx.setFillColor(bg.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

        UIGraphicsPushContext(ctx)
        ctx.translateBy(x: 0, y: CGFloat(H))
        ctx.scaleBy(x: 1, y: -1)

        let w = CGFloat(W)
        // 顶部：位置 + 手牌
        drawText(pos, at: CGRect(x: 20, y: 16, width: w - 40, height: 32),
                 size: 24, weight: .semibold, color: UIColor(white: 0.62, alpha: 1))
        drawText(hand, at: CGRect(x: 20, y: 46, width: w - 40, height: 40),
                 size: 32, weight: .bold, color: .white)

        // 中部：结论
        let actColor = jam
            ? UIColor(red: 229 / 255, green: 72 / 255, blue: 77 / 255, alpha: 1)
            : UIColor(white: 0.45, alpha: 1)
        let actBox = CGRect(x: 16, y: 96, width: w - 32, height: 92)
        ctx.setFillColor(actColor.withAlphaComponent(0.18).cgColor)
        ctx.fill(actBox)
        ctx.setFillColor(actColor.cgColor)
        ctx.fill(CGRect(x: 16, y: 96, width: 6, height: 92))
        drawText(action, at: CGRect(x: 36, y: 112, width: w - 60, height: 64),
                 size: 52, weight: .heavy, color: actColor)

        // 底部：细节
        drawText(detail, at: CGRect(x: 20, y: 200, width: w - 40, height: 26),
                 size: 19, weight: .medium, color: UIColor(white: 0.72, alpha: 1))
        drawText(worst, at: CGRect(x: 20, y: 228, width: w - 40, height: 26),
                 size: 19, weight: .regular,
                 color: UIColor(red: 210 / 255, green: 153 / 255, blue: 34 / 255, alpha: 1))

        UIGraphicsPopContext()
    }

    private func drawText(_ s: String, at r: CGRect, size: CGFloat,
                          weight: UIFont.Weight, color: UIColor) {
        if s.isEmpty { return }
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: p
        ]
        (s as NSString).draw(in: r, withAttributes: attrs)
    }

    private func enqueue(_ pb: CVPixelBuffer) {
        var fmt: CMVideoFormatDescription?
        let fst = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pb,
            formatDescriptionOut: &fmt)
        guard fst == noErr, let f = fmt else {
            NSLog("AOF PiP: 格式描述失败 %ld", fst)
            return
        }

        let dur = CMTime(value: 60, timescale: timescale)   // 0.1 秒
        var timing = CMSampleTimingInfo(
            duration: dur,
            presentationTimeStamp: pts,
            decodeTimeStamp: .invalid)
        pts = pts + dur

        var sb: CMSampleBuffer?
        let sst = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pb,
            formatDescription: f,
            sampleTiming: &timing,
            sampleBufferOut: &sb)
        guard sst == noErr, let s = sb else {
            NSLog("AOF PiP: 组装帧失败 %ld", sst)
            return
        }
        if displayLayer.status == .failed {
            displayLayer.flush()
            pts = .zero
        }
        displayLayer.enqueue(s)
    }

    // MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        return CMTimeRange(start: .zero,
                           duration: CMTime(seconds: 86400, preferredTimescale: timescale))
    }

    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool {
        return !playing
    }

    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying p: Bool) {
        playing = p
    }

    func pictureInPictureController(_ c: AVPictureInPictureController,
                                    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
    }

    func pictureInPictureController(_ c: AVPictureInPictureController,
                                    skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    // MARK: - AVPictureInPictureControllerDelegate

    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        NSLog("AOF PiP: 已启动")
    }

    func pictureInPictureController(_ c: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        NSLog("AOF PiP: 启动失败 %@", error.localizedDescription)
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        // 用户手动关掉就尊重用户，不再自动弹回来。
        NSLog("AOF PiP: 已停止")
    }

    func stop() {
        wantVisible = false
        pip?.stopPictureInPicture()
    }
}
