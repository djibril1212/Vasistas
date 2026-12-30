import Foundation

/// The gestures of iOS itself, the ones that start at an edge or with two fingers.
public enum SystemGesture: String, CaseIterable {
    case back
    case appSwitcher = "app_switcher"
    case notifications
    case controlCenter = "control_center"
    case spotlight

    public func perform(on phone: PhoneControl, pause: TimeInterval = 0.6) throws {
        if self == .back { return try phone.back() }
        if try phone.perform(self) { return }
        // Search is pulled down from the middle of the Home Screen, not from an app.
        if self == .spotlight {
            try phone.home()
            Thread.sleep(forTimeInterval: pause)
        }
        let screen = try phone.screen()
        let (w, h) = (Double(screen.width), Double(screen.height))
        switch self {
        case .notifications: try phone.swipe(x1: w * 0.2, y1: 2, x2: w * 0.2, y2: h * 0.75)
        case .controlCenter: try phone.swipe(x1: w * 0.95, y1: 2, x2: w * 0.95, y2: h * 0.6)
        case .appSwitcher:
            // Up from the bottom, then resting: lifting at once would only go Home.
            try phone.swipe(x1: w / 2, y1: h - 1, x2: w / 2, y2: h * 0.55, hold: 0, duration: 0.5, linger: 0.8)
        case .spotlight: try phone.swipe(x1: w / 2, y1: h * 0.4, x2: w / 2, y2: h * 0.7)
        case .back: break
        }
    }
}

extension PhoneControl {
    /// Spreads or closes two fingers, around a point or the middle of the screen.
    public func zoom(in closer: Bool, x: Double? = nil, y: Double? = nil) throws {
        let screen = try screen()
        let width = Double(min(screen.width, screen.height))
        let (near, far) = (width * 0.15, width * 0.65)
        try pinch(x: x ?? Double(screen.width) / 2, y: y ?? Double(screen.height) / 2,
                  from: closer ? near : far, to: closer ? far : near)
    }
}
