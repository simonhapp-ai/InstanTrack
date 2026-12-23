import Foundation

/// The bar while a photo is recognised. Nobody knows how long that takes (1–10 s), so it follows the time, not the work:
/// medium → fast → slow, and never full by itself. The view fills it the moment the result is there.
public enum LoadingCurve {
    /// Never reached: only a real result fills the bar.
    public static let ceiling = 0.95
    private static let mediumUntil = 1.5, fastUntil = 4.0
    private static let afterMedium = 0.18, afterFast = 0.68

    public static func progress(after seconds: Double) -> Double {
        switch seconds {
        case ..<0: 0
        case ..<mediumUntil: afterMedium * seconds / mediumUntil
        case ..<fastUntil: afterMedium + (afterFast - afterMedium) * (seconds - mediumUntil) / (fastUntil - mediumUntil)
        default: ceiling - (ceiling - afterFast) * exp(-(seconds - fastUntil) / 5)
        }
    }
}
