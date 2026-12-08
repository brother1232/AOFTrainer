// App 与广播扩展之间的共享存储。
// 有 App Group 就用 App Group（需要付费开发者账号），
// 没有就退回各自沙盒 + 剪贴板同步 —— 免费签名也能用。

import Foundation
#if canImport(UIKit)
import UIKit
#endif

#if canImport(UIKit)
public enum SharedStore {

    public static let groupID = "group.com.aof.trainer"

    /// App Group 容器；免费签名下为 nil
    public static func container() -> URL? {
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    public static var hasGroup: Bool { return container() != nil }

    /// 数据目录（对手库、战绩）
    public static func dataDir() -> URL {
        let base: URL
        if let c = container() {
            base = c.appendingPathComponent("aof", isDirectory: true)
        } else {
            let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            base = d.appendingPathComponent("aof", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    // MARK: - 运行状态（悬浮窗每帧写，主界面轮询读）

    private static var stateURL: URL { return dataDir().appendingPathComponent("state.json") }

    public struct State {
        public var running = false
        public var posText = ""
        public var handText = ""
        public var eq = 0.0
        public var ev = 0.0
        public var jam = false
        public var actionText = ""
        public var hands = 0
        public var worstName = ""
        public var worstBB = 0.0
        public var lastFrame: String = ""     // 最近一帧的 PNG（调试用），可为空
    }

    public static func writeState(_ s: State) {
        let dict: [String: Any] = [
            "running": s.running,
            "posText": s.posText,
            "handText": s.handText,
            "eq": s.eq,
            "ev": s.ev,
            "jam": s.jam,
            "actionText": s.actionText,
            "hands": s.hands,
            "worstName": s.worstName,
            "worstBB": s.worstBB
        ]
        if let d = try? JSONSerialization.data(withJSONObject: dict) {
            try? d.write(to: stateURL, options: .atomic)
        }
    }

    public static func readState() -> State {
        var s = State()
        guard let d = try? Data(contentsOf: stateURL),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return s }
        s.running = o["running"] as? Bool ?? false
        s.posText = o["posText"] as? String ?? ""
        s.handText = o["handText"] as? String ?? ""
        s.eq = o["eq"] as? Double ?? 0
        s.ev = o["ev"] as? Double ?? 0
        s.jam = o["jam"] as? Bool ?? false
        s.actionText = o["actionText"] as? String ?? ""
        s.hands = o["hands"] as? Int ?? 0
        s.worstName = o["worstName"] as? String ?? ""
        s.worstBB = o["worstBB"] as? Double ?? 0
        return s
    }

    // MARK: - 无 App Group 时的剪贴板同步

    public static let pastePrefix = "AOFOPP1:"

    /// 扩展侧：把对手库压成文本，供主 App 粘贴
    public static func exportForPasteboard() -> String? {
        let f = dataDir().appendingPathComponent("opponents.tsv")
        guard let d = try? Data(contentsOf: f) else { return nil }
        return pastePrefix + d.base64EncodedString()
    }

    /// 主 App 侧：从剪贴板导入
    @discardableResult
    public static func importFromPasteboard() -> Bool {
        guard let t = UIPasteboard.general.string, t.hasPrefix(pastePrefix) else { return false }
        let b64 = String(t.dropFirst(pastePrefix.count))
        guard let d = Data(base64Encoded: b64) else { return false }
        try? d.write(to: dataDir().appendingPathComponent("opponents.tsv"), options: .atomic)
        // 小图没法一起搬，重排名时再补
        return true
    }
}
#endif
