// 广播上传扩展：接收录屏帧 -> 识别 -> 决策 -> 更新画中画。
//
// 只在系统录屏真正开始后被唤醒，内存预算很紧（约 50MB），
// 所以每帧都包在 autoreleasepool 里，位图不复用大对象。

import ReplayKit
import CoreMedia
import UIKit

class SampleHandler: RPBroadcastSampleHandler, EngineSink {

    private let rec = Recognizer()
    private let seats = Seats()
    private let tracker = HandTracker()
    private var engine: Engine?
    private let pip = PiPOverlay()

    private var frameNo = 0
    private var lastSeat: SeatFrame?
    private var lastSeatTs = 0.0
    private var lastRankTs = 0.0
    private var lastStateTs = 0.0
    private var worstLine = ""
    private var myHands = 0
    private let drawQ = DispatchQueue(label: "aof.draw")

    // MARK: - 生命周期

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        if let u = Bundle.main.url(forResource: "tpl_rank", withExtension: "bin"),
           let d = try? Data(contentsOf: u) {
            rec.loadTemplates(d)
            NSLog("AOF: 模板 %d 条", rec.templateCount)
        } else {
            NSLog("AOF: 模板未找到")
        }

        let dir = SharedStore.dataDir()
        Opponents.shared.configure(directory: dir)
        HandLog.configure(directory: dir)
        NSLog("AOF: 数据目录 %@", dir.path)

        engine = Engine(sink: self)
        pip.start()
        writeState(running: true)

        // 诊断标记：扩展一启动就写剪贴板，用于确认扩展是否被系统唤醒，
        // 以及 rank 模板是否成功载入。templates=0 说明模板没打进包。
        // 录屏开始后立即切到备忘录长按粘贴即可看到。
        UIPasteboard.general.string = String(
            format: "AOF-START-OK templates=%d", rec.templateCount)
    }

    override func broadcastFinished() {
        tracker.flush()
        myHands = tracker.hands
        writeState(running: false)
        pip.stop()
        engine = nil

        // 没有 App Group 时，主 App 读不到扩展的数据。
        // 录屏结束这一刻把统计塞进剪贴板，切回 App 点「同步排行」就能导进去。
        if !SharedStore.hasGroup, let txt = SharedStore.exportForPasteboard() {
            UIPasteboard.general.string = txt
            NSLog("AOF: 已写入剪贴板（%d 字符）", txt.count)
        }
        NSLog("AOF: 结束，共 %d 手", myHands)
    }

    override func broadcastPaused() {
        writeState(running: false)
    }

    override func broadcastResumed() {
        writeState(running: true)
    }

    // MARK: - 每帧

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer,
                                      with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }
        frameNo += 1
        // 30~60fps 的录屏降到 6~12fps，够用且不烫
        if frameNo % 5 != 0 { return }
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        autoreleasepool {
            guard let img = ImageBridge.toImg(pb, targetWidth: 420) else { return }
            let r = rec.read(img)
            let now = CACurrentMediaTime()

            // 座位/昵称变化慢，降频到 ~3.5 次/秒
            if now - lastSeatTs > 0.28 && r.box1 != nil {
                lastSeatTs = now
                if let full = ImageBridge.toImg(pb, targetWidth: 750) {
                    let k = Double(full.w) / Double(img.w)
                    lastSeat = seats.detect(full,
                                            myCards: union(scale(r.box1, k), scale(r.box2, k)))
                }
            }

            tracker.onFrame(r, lastSeat)
            engine?.onFrame(r)
        }
    }

    private func scale(_ b: Box?, _ k: Double) -> Box? {
        guard let b = b else { return nil }
        return Box(x: Int(Double(b.x) * k), y: Int(Double(b.y) * k),
                   w: Int(Double(b.w) * k), h: Int(Double(b.h) * k))
    }

    private func union(_ a: Box?, _ b: Box?) -> Box? {
        guard let a = a else { return b }
        guard let b = b else { return a }
        let x = min(a.x, b.x), y = min(a.y, b.y)
        let r = max(a.right, b.right), bo = max(a.bottom, b.bottom)
        return Box(x: x, y: y, w: r - x, h: bo - y)
    }

    // MARK: - EngineSink

    func onUpdate(_ d: Decision) {
        let action: String
        if !d.actionText.isEmpty {
            action = d.actionText
        } else {
            action = d.jam ? "全下 ALL-IN" : "弃牌 FOLD"
        }
        let detail = String(format: "胜率 %.1f%%   EV %+.2f", d.eq * 100, d.ev)
        let head = d.tag.isEmpty ? d.posText : "\(d.posText) · \(d.tag)"

        let now = CACurrentMediaTime()
        refreshRank(now)

        let jam = d.jam
        let pos = head
        let hand = d.handText.isEmpty ? "—" : d.handText
        let worst = worstLine
        let decision = d.copiable
        drawQ.async { [weak self] in
            self?.pip.render(pos: pos, hand: hand, action: action,
                             detail: detail, worst: worst, jam: jam)
            _ = decision
        }

        if now - lastStateTs > 0.4 {
            lastStateTs = now
            var s = SharedStore.State()
            s.running = true
            s.posText = d.posText
            s.handText = d.handText
            s.eq = d.eq
            s.ev = d.ev
            s.jam = d.jam
            s.actionText = action
            s.hands = tracker.hands
            SharedStore.writeState(s)
        }
    }

    func onIdle() {
        let now = CACurrentMediaTime()
        refreshRank(now)
        let worst = worstLine
        drawQ.async { [weak self] in
            self?.pip.render(pos: "等待牌局", hand: "—",
                             action: "·", detail: "没认到手牌，看一眼手机画面",
                             worst: worst, jam: false)
        }
    }

    private func refreshRank(_ now: Double) {
        if now - lastRankTs < 12 && !worstLine.isEmpty { return }
        lastRankTs = now
        let rank = Opponents.shared.ranking()
        if let o = rank.first, o.hands >= 10 {
            worstLine = String(format: "最差：%@  %+.1f bb/百手",
                               o.display(), -o.bb100())
        } else if let o = rank.first {
            worstLine = "最差：\(o.display())（样本 \(o.hands) 手）"
        } else {
            worstLine = ""
        }
    }

    private func writeState(running: Bool) {
        var s = SharedStore.readState()
        s.running = running
        s.hands = tracker.hands
        if !running {
            s.actionText = ""
        }
        SharedStore.writeState(s)
    }
}
