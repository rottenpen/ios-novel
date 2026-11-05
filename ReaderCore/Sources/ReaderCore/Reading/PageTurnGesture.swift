import Foundation

/// 阅读正文的横向拖动规则，位移单位为屏幕点。
public enum PageTurnGesture {
    public static func offset(horizontal: Double, vertical: Double, width: Double) -> Double {
        guard width > 0, abs(horizontal) > abs(vertical) else { return 0 }
        return min(width, max(-width, horizontal))
    }

    /// 左边缘专用于退出，正文内部横滑仍用于翻页。
    public static let exitEdgeWidth: Double = 24

    public static func isExitEdge(startX: Double) -> Bool {
        startX >= 0 && startX <= exitEdgeWidth
    }

    public static func shouldExit(horizontal: Double, vertical: Double) -> Bool {
        horizontal >= 80 && horizontal > abs(vertical) * 1.5
    }

    public static func direction(horizontal: Double, vertical: Double) -> Int {
        guard abs(horizontal) > abs(vertical), abs(horizontal) > 35 else { return 0 }
        return horizontal < 0 ? 1 : -1
    }
}
