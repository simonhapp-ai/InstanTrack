import XCTest
@testable import InstanTrackKit

final class SupabaseRowTests: XCTestCase {
    func testClearedOptionalsAreSentAsExplicitNull() throws {
        var session = WorkoutSession(userId: UUID(), startedAt: .now, pausedAt: .now, focus: .push)
        session.pausedAt = nil // resumed on this device – the server must forget the pause too
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: SyncCoding.encodeRow(session)) as? [String: Any])
        XCTAssertTrue(object["paused_at"] is NSNull)
        XCTAssertTrue(object["ended_at"] is NSNull)
        XCTAssertEqual(Set(object.keys), Set(WorkoutSession.tableColumns))
    }

    func testEncodeRowIsDeterministicAndRoundTrips() throws {
        let log = SetLog(userId: UUID(), workoutExerciseId: UUID(), setNumber: 2, weight: 82.5, reps: 10, rir: nil)
        let first = try SyncCoding.encodeRow(log)
        let second = try SyncCoding.encodeRow(log)
        XCTAssertEqual(first, second)
        let decoded = try SyncCoding.makeDecoder().decode(SetLog.self, from: first)
        XCTAssertEqual(decoded.weight, 82.5)
        XCTAssertNil(decoded.rir)
    }

    /// Every column the app writes must exist in the Postgres schema.
    func testSwiftColumnsMatchMigrations() throws {
        let migration = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("supabase/migrations/20261130000001_core_schema.sql")
        // Drop "--" comments, they may contain ";".
        let sql = try String(contentsOf: migration, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in line.range(of: "--").map { String(line[..<$0.lowerBound]) } ?? String(line) }
            .joined(separator: "\n")

        let tables: [SyncEntityType: [String]] = [
            .profile: UserProfile.tableColumns,
            .customExercise: CustomExercise.tableColumns,
            .workoutSession: WorkoutSession.tableColumns,
            .workoutExercise: WorkoutExerciseEntry.tableColumns,
            .setLog: SetLog.tableColumns,
            .foodProduct: FoodProduct.tableColumns,
            .foodEntry: FoodEntry.tableColumns,
            .bodyWeight: BodyWeightEntry.tableColumns,
            .conversionPreference: ConversionPreference.tableColumns,
        ]
        XCTAssertEqual(Set(tables.keys), Set(SyncEntityType.allCases))

        for (type, columns) in tables {
            let header = "create table public.\(type.tableName) ("
            let start = try XCTUnwrap(sql.range(of: header), "missing table \(type.tableName)")
            let rest = sql[start.upperBound...]
            let body = rest[..<(rest.range(of: "\n);")?.lowerBound ?? rest.endIndex)]
            let sqlColumns = Set(body.split(separator: "\n").compactMap { line -> String? in
                let word = line.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init)
                guard let word, let first = word.first, first.isLetter, !["check", "unique", "primary"].contains(word) else { return nil }
                return word
            })
            for column in columns {
                XCTAssertTrue(sqlColumns.contains(column), "\(type.tableName).\(column) is missing in the migration")
            }
            XCTAssertTrue(sqlColumns.contains("synced_at"), "\(type.tableName) needs synced_at for pulls")
        }
    }
}
