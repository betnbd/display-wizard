import Foundation

/// A single display snapshot supplies scale buttons, resolution and refresh menus, and favorites.
struct ModeChoices: Identifiable {
    let display: DisplayInfo
    var id: UInt32 { display.id }
    let current: DisplayModeInfo?
    let refreshRates: [DisplayModeInfo]
    let grouped: [DisplayModeInfo]
    let scalePresets: [DisplayModeInfo]
    private let preferred: [FavoriteResolution: DisplayModeInfo]

    init(_ display: DisplayInfo) {
        self.display = display
        let current = display.modes.first { $0.id == display.currentModeID }
        self.current = current
        let groups = Dictionary(grouping: display.modes, by: FavoriteResolution.init(mode:))
        refreshRates = current.flatMap { groups[FavoriteResolution(mode: $0)] } ?? []
        let target = current?.refreshRate ?? 60
        let preferred = groups.compactMapValues { modes in
            modes.min { lhs, rhs in
                if lhs.id == display.currentModeID { return true }
                if rhs.id == display.currentModeID { return false }
                return abs(lhs.refreshRate - target) < abs(rhs.refreshRate - target)
            }
        }
        self.preferred = preferred
        grouped = preferred.values.sorted {
            if $0.width != $1.width { return $0.width < $1.width }
            if $0.height != $1.height { return $0.height < $1.height }
            return $0.pixelWidth > $1.pixelWidth
        }
        scalePresets = Self.presets(grouped, for: display)
    }

    static func refreshLabel(_ value: Double) -> String {
        guard value > 0 else { return "Adaptive" }
        return abs(value - value.rounded()) < 0.01 ? "\(Int(value.rounded())) Hz" : String(format: "%.2f Hz", value)
    }

    /// Scale is physical panel pixels per logical pixel, not render-buffer density.
    static func scale(_ mode: DisplayModeInfo, for display: DisplayInfo) -> Double? {
        guard let width = display.nativeWidth, let height = display.nativeHeight,
              width > 0, height > 0, mode.width > 0, mode.height > 0 else { return nil }
        let horizontal = Double(width) / Double(mode.width)
        let vertical = Double(height) / Double(mode.height)
        // Do not assign one scale to letterboxed or stretched aspect ratios.
        guard abs(horizontal / vertical - 1) < 0.015 else { return nil }
        return horizontal
    }

    static func scaleLabel(_ mode: DisplayModeInfo, for display: DisplayInfo) -> String {
        guard let value = scale(mode, for: display) else { return "\(mode.width) × \(mode.height)" }
        let rounded = (value * 100).rounded() / 100
        let number = String(format: "%.2f", rounded).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
        return (abs(value - rounded) > 0.0001 ? "≈" : "") + number + "×"
    }

    static func exactLabel(_ mode: DisplayModeInfo, for display: DisplayInfo) -> String {
        let resolution = "\(mode.width) × \(mode.height)"
        guard let value = scale(mode, for: display) else { return mode.label }
        let percent = value * 100
        let approximation = abs(percent - percent.rounded()) > 0.05 ? "≈" : ""
        return resolution + " (\(approximation)\(Int(percent.rounded()))%)" + (mode.isHiDPI ? " · HiDPI" : "")
    }

    /// Each benchmark selects a real available mode within 6%, retaining its
    /// actual scale label. Equal logical sizes prefer HiDPI, then active refresh.
    private static func presets(_ modes: [DisplayModeInfo], for display: DisplayInfo) -> [DisplayModeInfo] {
        let candidates = modes.compactMap { mode in
            scale(mode, for: display).map { (mode: mode, scale: $0) }
        }
        var seen: Set<Int32> = []
        return [1.0, 1.25, 1.5, 1.75, 2.0].compactMap { benchmark -> DisplayModeInfo? in
            let nearby = candidates.lazy.filter { abs($0.scale / benchmark - 1) <= 0.06 }
            guard let best = nearby.min(by: { lhs, rhs in
                let left = abs(lhs.scale - benchmark)
                let right = abs(rhs.scale - benchmark)
                if abs(left - right) > 0.00001 { return left < right }
                if lhs.mode.isHiDPI != rhs.mode.isHiDPI { return lhs.mode.isHiDPI }
                if lhs.mode.id == display.currentModeID { return true }
                if rhs.mode.id == display.currentModeID { return false }
                return lhs.mode.id < rhs.mode.id
            }), seen.insert(best.mode.id).inserted else { return nil }
            return best.mode
        }
    }

    func favorites(_ favorites: [FavoriteResolution]) -> [DisplayModeInfo] {
        // Unavailable favorites stay saved so they return with the same display
        // connection, but only currently selectable modes appear in the menu.
        var seen: Set<FavoriteResolution> = []
        return favorites.compactMap { favorite in
            guard seen.insert(favorite).inserted else { return nil }
            return preferred[favorite]
        }
    }
}
