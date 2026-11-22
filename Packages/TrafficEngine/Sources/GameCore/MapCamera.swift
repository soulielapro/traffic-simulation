import Foundation

/// The part of the map shown on screen: zoom and centre, in metres. At zoom 1 the focus (the
/// area open to building, or the whole map) fits in the view, inside its margins (the room
/// taken by the controls drawn over the map); the camera never moves the focus further than
/// the margins allow, so every part of it can be brought out from under the controls.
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
    /// Room kept free at each edge of the view, in points (0 by default).
    public private(set) var marginTop: Double = 0
    public private(set) var marginLeft: Double = 0
    public private(set) var marginBottom: Double = 0
    public private(set) var marginRight: Double = 0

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

    /// Keeps room at the edges of the view for the controls drawn over the map.
    public mutating func setMargins(top: Double, left: Double, bottom: Double, right: Double) {
        marginTop = max(top, 0)
        marginLeft = max(left, 0)
        marginBottom = max(bottom, 0)
        marginRight = max(right, 0)
    }

    /// The part of the view inside the margins: its size and its centre, in points. When the
    /// view is too small for the margins, the whole view.
    private func usable(viewWidth: Double, viewHeight: Double) -> (width: Double, height: Double, x: Double, y: Double) {
        let width = viewWidth - marginLeft - marginRight
        let height = viewHeight - marginTop - marginBottom
        if width < viewWidth * 0.5 || height < viewHeight * 0.5 {
            return (max(viewWidth, 1), max(viewHeight, 1), viewWidth / 2, viewHeight / 2)
        }
        return (width, height, marginLeft + width / 2, marginTop + height / 2)
    }

    /// Points per metre for a view of the given size.
    public func scale(viewWidth: Double, viewHeight: Double) -> Double {
        let area = usable(viewWidth: viewWidth, viewHeight: viewHeight)
        let fit = min(area.width / focusWidth, area.height / focusHeight) * 0.96
        return fit * zoom
    }

    /// Where the point (0, 0) of the map is on screen: with the scale, the whole transform.
    public func origin(viewWidth: Double, viewHeight: Double) -> (x: Double, y: Double) {
        toScreen(0, 0, viewWidth: viewWidth, viewHeight: viewHeight)
    }

    public func toScreen(_ x: Double, _ y: Double, viewWidth: Double, viewHeight: Double) -> (x: Double, y: Double) {
        let s = scale(viewWidth: viewWidth, viewHeight: viewHeight)
        let area = usable(viewWidth: viewWidth, viewHeight: viewHeight)
        return ((x - centerX) * s + area.x, (y - centerY) * s + area.y)
    }

    public func toWorld(_ x: Double, _ y: Double, viewWidth: Double, viewHeight: Double) -> (x: Double, y: Double) {
        let s = scale(viewWidth: viewWidth, viewHeight: viewHeight)
        let area = usable(viewWidth: viewWidth, viewHeight: viewHeight)
        return ((x - area.x) / s + centerX, (y - area.y) / s + centerY)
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

    /// Keeps the focus in view: when it is larger than the part of the view inside the
    /// margins, its edges cannot go further than the edges of that part; otherwise it stays
    /// centred in it.
    private mutating func clamp(viewWidth: Double, viewHeight: Double) {
        let s = scale(viewWidth: viewWidth, viewHeight: viewHeight)
        let area = usable(viewWidth: viewWidth, viewHeight: viewHeight)
        let halfWidth = area.width / (2 * s)
        let halfHeight = area.height / (2 * s)
        let maxX = focusMinX + focusWidth
        let maxY = focusMinY + focusHeight
        centerX = focusWidth > 2 * halfWidth ? min(max(centerX, focusMinX + halfWidth), maxX - halfWidth) : focusMinX + focusWidth / 2
        centerY = focusHeight > 2 * halfHeight ? min(max(centerY, focusMinY + halfHeight), maxY - halfHeight) : focusMinY + focusHeight / 2
    }
}
