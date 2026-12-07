import SwiftUI

public enum AppTheme {
    /// Calibrated Taipei Tech Cobalt — single primary accent
    public static let accent = Color(red: 0.114, green: 0.357, blue: 0.620)
    public static let success = Color(red: 0.118, green: 0.557, blue: 0.353)
    public static let videoBadge = Color(red: 0.722, green: 0.420, blue: 0.067)
    public static let skipped = Color(red: 0.420, green: 0.447, blue: 0.502)
    public static let error = Color(red: 0.788, green: 0.231, blue: 0.231)

    /// Calm, low-saturation course tints for timetable cards
    private static let coursePalette: [Color] = [
        Color(red: 0.14, green: 0.42, blue: 0.68),
        Color(red: 0.15, green: 0.52, blue: 0.46),
        Color(red: 0.45, green: 0.38, blue: 0.65),
        Color(red: 0.68, green: 0.42, blue: 0.18),
        Color(red: 0.22, green: 0.48, blue: 0.34),
        Color(red: 0.58, green: 0.31, blue: 0.44),
        Color(red: 0.26, green: 0.44, blue: 0.56),
        Color(red: 0.55, green: 0.45, blue: 0.20)
    ]

    public static func courseTint(for courseId: String) -> Color {
        var hash: UInt64 = 5381
        for byte in courseId.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return coursePalette[Int(hash % UInt64(coursePalette.count))]
    }

    public static func formatBytes(_ bytes: Int64) -> String {
        guard bytes >= 0 else { return "計算中..." }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
