// 牌的工具方法。rank 0..12 依次为 2,3,4,5,6,7,8,9,T,J,Q,K,A；suit 0=♠ 1=♥ 2=♦ 3=♣

import Foundation

public enum Cards {
    public static let rankChar = ["2", "3", "4", "5", "6", "7", "8", "9", "T", "J", "Q", "K", "A"]
    public static let suitChar = ["♠", "♥", "♦", "♣"]

    @inline(__always) public static func make(_ r: Int, _ s: Int) -> Int { return r * 4 + s }
    @inline(__always) public static func rankOf(_ card: Int) -> Int { return card / 4 }
    @inline(__always) public static func suitOf(_ card: Int) -> Int { return card % 4 }
    @inline(__always) public static func valid(_ card: Int) -> Bool { return card >= 0 && card < 52 }

    /// 两张牌 -> 169 类索引，非法返回 -1
    public static func handClass(_ a: Int, _ b: Int) -> Int {
        if !valid(a) || !valid(b) { return -1 }
        let suited = suitOf(a) == suitOf(b)
        return Strategy.handClass(rankOf(a), rankOf(b), suited: suited)
    }

    public static func name(_ card: Int) -> String {
        if !valid(card) { return "?" }
        return rankChar[rankOf(card)] + suitChar[suitOf(card)]
    }
}

public enum Position {
    public static let utg = 0
    public static let btn = 1
    public static let sb = 2
    public static let bb = 3
    public static let names = ["UTG", "BTN", "SB", "BB"]

    public static func name(_ p: Int) -> String {
        if p >= 0 && p < 4 { return names[p] }
        return "?"
    }
}
