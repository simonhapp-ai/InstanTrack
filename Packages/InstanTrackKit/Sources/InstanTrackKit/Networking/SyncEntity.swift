import Foundation

/// Every table the app synchronises. The order is the dependency order used for
/// pulling (parents before children). Pushing follows the outbox FIFO order,
/// which already respects dependencies because parents are created first.
public enum SyncEntityType: String, Codable, CaseIterable, Sendable {
    case profile = "profiles"
    case customExercise = "custom_exercises"
    case workoutSession = "workout_sessions"
    case workoutExercise = "workout_exercises"
    case setLog = "set_logs"
    case foodProduct = "food_products"
    case foodEntry = "food_entries"
    case bodyWeight = "body_weight_entries"
    case conversionPreference = "user_conversion_preferences"
    case trainingPlan = "training_plans"
    case sportActivity = "sport_activities"
    case dailyCheckIn = "daily_checkins"

    public var tableName: String { rawValue }
}

public enum SyncOperation: String, Codable, Sendable {
    case insert, update, delete
}

/// JSON coding used for outbox payloads. ISO-8601 with fractional seconds keeps
/// millisecond precision for last-write-wins comparisons.
public enum SyncCoding {
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(formatter().string(from: date))
        }
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = parse(text) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date: \(text)")
        }
        return decoder
    }

    /// Parses ISO-8601 timestamps with or without fractional seconds, and Postgres'
    /// microsecond variant ("2026-11-30T10:00:00.123456+00:00").
    public static func parse(_ text: String) -> Date? {
        if let date = formatter().date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: text) { return date }
        // Trim microseconds to milliseconds.
        if let match = text.firstMatch(of: /^(.+\.\d{3})\d+(.*)$/) {
            return formatter().date(from: String(match.1) + String(match.2))
        }
        return nil
    }

    private static func formatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }
}

/// A value stored as one row of a Supabase table. `tableColumns` lists every
/// column the client writes, so uploads can send explicit `null`s: PostgREST
/// upserts only touch columns present in the body, and a value cleared on the
/// device (e.g. `paused_at` after resuming) must be cleared on the server too.
public protocol SupabaseRow: Codable {
    static var tableColumns: [String] { get }
}

extension UserProfile: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension DailyCheckIn: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension SportActivity: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension WorkoutSession: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension WorkoutExerciseEntry: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension SetLog: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension CustomExercise: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension BodyWeightEntry: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension ConversionPreference: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension FoodProduct: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension TrainingPlan: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension FoodEntry: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension SyncCoding {
    /// Encodes a row for upload/caching: every column present (missing optionals as `null`),
    /// keys sorted so equal rows produce equal bytes.
    public static func encodeRow<T: SupabaseRow>(_ value: T) throws -> Data {
        let data = try makeEncoder().encode(value)
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return data }
        for column in T.tableColumns where object[column] == nil {
            object[column] = NSNull()
        }
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
}
