import CoreGraphics
import Foundation

/// Keeps the companion on screen, and puts its card on the side that has room.
public enum Placement {
    public static let window = CGSize(width: 340, height: 480)
    static let margin = 12.0
    static let petHeight = 176.0

    /// Where the companion's bottom edge sits inside the window.
    static func petBottom(cardBelow: Bool) -> Double { cardBelow ? window.height - margin - petHeight : margin }

    public static func fit(origin: CGPoint, cardBelow: Bool, screen: CGRect) -> (origin: CGPoint, cardBelow: Bool) {
        let bottom = min(max(origin.y + petBottom(cardBelow: cardBelow), screen.minY), screen.maxY - petHeight)
        let above = screen.maxY - (bottom + petHeight), under = bottom - screen.minY
        let need = window.height - 2 * margin - petHeight
        let below = above < need && under > above
        let x = min(max(origin.x, screen.minX - 20), screen.maxX - window.width + margin)
        return (CGPoint(x: x, y: bottom - petBottom(cardBelow: below)), below)
    }
}
