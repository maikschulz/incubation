import Foundation

/// The Settings window's "Graphics" section.
enum GraphicsSettings {
    private static let fullResolutionKey = "FullResolution"

    /// Whether the game is drawn at the window's own resolution, the 3D pictures with all of its detail, instead of as the original's 640 x 480 stretched to the window (default: no).
    static var fullResolution: Bool {
        get { UserDefaults.standard.bool(forKey: fullResolutionKey) }
        set { UserDefaults.standard.set(newValue, forKey: fullResolutionKey) }
    }
}
