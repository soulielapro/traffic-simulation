import Foundation

/// The part of the map shown on screen: zoom and centre, in metres. At zoom 1 the focus (the
/// area open to building, or the whole map) fits in the view; the camera never shows more than
/// a margin outside the focus.
public struct MapCamera: Sendable, Equatable {
    public static let maxZoom = 4.0

    public let worldWidth: Double
    public let worldHeight: Double
    /// The rectangle that fills the view at zoom 1, in metres.
    public private(set) var focusMinX: Double = 0
    public private(set) var focusMinY: Double = 0
    public private(set) var focusWidth: Double
    public private(set) var focusHeight: Double
    public private(set) var zoom: Double = 1
    public private(set) var centerX: Double
    public private(set) var centerY: Double

    public init(worldWidth: Double, worldHeight: Double) {
        self.worldWidth = max(worldWidth, 1)
        self.worldHeight = max(worldHeight, 1)
        focusWidth = self.worldWidth
        focusHeight = self.worldHeight
        centerX = self.worldWidth / 2
        centerY = self.worldHeight / 2
    }

    /// Shows another part of the map at zoom 1: the view is centred on it and fits it.
    public mutating func setFocus(minX: Double, minY: Double, width: Double, height: Double) {
        focusMinX = minX
        focusMinY = minY
        focusWidth = max(width, 1)
        focusHeight = max(height, 1)
        zoom = 1
        centerX = minX + focusWidth / 2
        centerY = minY + focusHeight / 2
    }

    /// Points per metre for a view of the given size.
    public func scale(viewWidth: Double, viewHeight: Double) -> Double {
        let fit = min(max(viewWidth, 1) / focusWidth, max(viewHeight, 1) / focusHeight) * 0.96
        return fit * zoom
    }

    public func toScreen(_ x: Double, _ y: Double, viewWidth: Double, viewHeight: Double) -> (x: Double, y: Double) {
        let s = scale(viewWidth: viewWidth, viewHeight: viewHeight)
        return ((x - centerX) * s + viewWidth / 2, (y - centerY) * s + viewHeight / 2)
    }

    public func toWorld(_ x: Double, _ y: Double, viewWidth: Double, viewHeight: Double) -> (x: Double, y: Double) {
        let s = scale(viewWidth: viewWidth, viewHeight: viewHeight)
        return ((x - viewWidth / 2) / s + centerX, (y - viewHeight / 2) / s + centerY)
    }

    /// Moves the map with the finger: a drag of (dx, dy) points moves the content as much.
    public mutating func pan(dx: Double, dy: Double, viewWidth: Double, viewHeight: Double) {
        let s = scale(viewWidth: viewWidth, viewHeight: viewHeight)
        centerX -= dx / s
        centerY -= dy / s
        clamp(viewWidth: viewWidth, viewHeight: viewHeight)
    }

    public mutating func setZoom(_ value: Double, viewWidth: Double, viewHeight: Double) {
        zoom = min(max(value, 1), Self.maxZoom)
        clamp(viewWidth: viewWidth, viewHeight: viewHeight)
    }

    /// Keeps the focus in view: when it is larger than the view, its edges cannot go further
    /// than the edges of the view; otherwise it stays centred.
    private mutating func clamp(viewWidth: Double, viewHeight: Double) {
        let s = scale(viewWidth: viewWidth, viewHeight: viewHeight)
        let halfWidth = viewWidth / (2 * s)
        let halfHeight = viewHeight / (2 * s)
        let maxX = focusMinX + focusWidth
        let maxY = focusMinY + focusHeight
        centerX = focusWidth > 2 * halfWidth ? min(max(centerX, focusMinX + halfWidth), maxX - halfWidth) : focusMinX + focusWidth / 2
        centerY = focusHeight > 2 * halfHeight ? min(max(centerY, focusMinY + halfHeight), maxY - halfHeight) : focusMinY + focusHeight / 2
    }
}
