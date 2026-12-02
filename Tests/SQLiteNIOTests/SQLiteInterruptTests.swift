import XCTest
import SQLiteNIO
import NIOConcurrencyHelpers

final class SQLiteInterruptTests: XCTestCase {
    private let endlessQuery = """
        WITH RECURSIVE r(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM r) SELECT count(*) FROM r
        """

    func testInterruptFromAnotherThreadFailsTheRunningStatement() async throws {
        try await withOpenedConnection { conn in
            let running = Task { try await conn.query(self.endlessQuery) }
            // Interrupting before the statement starts is a no-op, so repeat until it has run.
            let interrupter = Thread {
                while !running.isCancelled {
                    Thread.sleep(forTimeInterval: 0.05)
                    conn.interrupt()
                }
            }
            interrupter.start()
            defer { running.cancel() }
            do {
                _ = try await running.value
                XCTFail("The statement should have been interrupted")
            } catch let error as SQLiteError {
                XCTAssertEqual(error.reason, .interrupt)
            }
        }
    }

    func testInterruptWithNothingRunningDoesNotAffectLaterStatements() async throws {
        try await withOpenedConnection { conn in
            conn.interrupt()
            let rows = try await conn.query("SELECT 1 AS one")
            XCTAssertEqual(rows.first?.column("one")?.integer, 1)
        }
    }

    func testInterruptAfterCloseIsANoOp() async throws {
        let conn = try await SQLiteConnection.open(storage: .memory)
        try await conn.close()
        conn.interrupt()
    }
}
