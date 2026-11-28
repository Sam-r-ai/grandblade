import Foundation

/// Locale-independent display strings (integer math only).
public enum Formatting {
    /// Floors to whole seconds: 0 -> "0:00", 65_000 -> "1:05", 3_723_000 -> "1:02:03"
    public static func duration(ms: Int) -> String {
        let total = max(0, ms) / 1000
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        let ss = s < 10 ? "0\(s)" : "\(s)"
        if h > 0 {
            let mm = m < 10 ? "0\(m)" : "\(m)"
            return "\(h):\(mm):\(ss)"
        }
        return "\(m):\(ss)"
    }

    /// Decimal units: 999 -> "999 B", 1_500 -> "1.5 KB", 1_234_000_000 -> "1.23 GB"
    public static func bytes(_ bytes: Int64) -> String {
        let value = max(0, bytes)
        if value < 1000 { return "\(value) B" }
        // name, unit size, decimals
        let units: [(String, Int64, Int)] = [("KB", 1_000, 1), ("MB", 1_000_000, 1),
                                             ("GB", 1_000_000_000, 2), ("TB", 1_000_000_000_000, 2)]
        var index = 0
        while index + 1 < units.count, value >= units[index + 1].1 { index += 1 }
        while true {
            let (name, unit, decimals) = units[index]
            let scale: Int64 = decimals == 1 ? 10 : 100
            var whole = value / unit
            var frac = ((value % unit) * scale + unit / 2) / unit
            if frac >= scale { whole += 1; frac -= scale }
            if whole >= 1000, index + 1 < units.count { index += 1; continue }
            let fracText = decimals == 1 ? "\(frac)" : (frac < 10 ? "0\(frac)" : "\(frac)")
            return "\(whole).\(fracText) \(name)"
        }
    }
}
