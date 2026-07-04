import Foundation
import Logging
import NIOCore
import NIOPosix
import VaporCSQLite

/// A custom collating sequence installed on a connection, comparing two UTF-8
/// text values with a Swift comparator. The collation mirrors
/// ``SQLiteCustomFunction``, but registers via `sqlite3_create_collation_v2` so
/// it drives `=`, `ORDER BY`, and collation-backed indexes directly — something
/// a scalar function key cannot do faithfully for locale-tailored comparison.
public final class SQLiteCollation: Sendable {
    /// The collating sequence name, as used in `... COLLATE <name>`.
    public let name: String

    private let compare: @Sendable (String, String) -> ComparisonResult

    public init(_ name: String, compare: @escaping @Sendable (String, String) -> ComparisonResult) {
        self.name = name
        self.compare = compare
    }

    /// Retains the comparator across the collation's lifetime; released by the
    /// `xDestroy` callback SQLite invokes when the collation is replaced or the
    /// connection closes.
    private final class Retained {
        let compare: @Sendable (String, String) -> ComparisonResult
        init(_ compare: @escaping @Sendable (String, String) -> ComparisonResult) { self.compare = compare }
    }

    /// Invokes `sqlite3_create_collation_v2()` to install the collation.
    /// See https://sqlite.org/c3ref/create_collation.html
    func install(in connection: SQLiteConnection) throws {
        let code = sqlite_nio_sqlite3_create_collation_v2(
            connection.handle.raw,
            self.name,
            SQLITE_UTF8,
            Unmanaged.passRetained(Retained(self.compare)).toOpaque(),
            { (context, lhsLength, lhsBytes, rhsLength, rhsBytes) -> Int32 in
                let compare = Unmanaged<Retained>.fromOpaque(context!).takeUnretainedValue().compare
                let lhs = String(decoding: UnsafeRawBufferPointer(start: lhsBytes, count: Int(lhsLength)), as: UTF8.self)
                let rhs = String(decoding: UnsafeRawBufferPointer(start: rhsBytes, count: Int(rhsLength)), as: UTF8.self)
                switch compare(lhs, rhs) {
                case .orderedAscending: return -1
                case .orderedSame: return 0
                case .orderedDescending: return 1
                }
            },
            { context in Unmanaged<Retained>.fromOpaque(context!).release() }
        )
        guard code == SQLITE_OK else {
            throw SQLiteError(statusCode: code, connection: connection)
        }
    }
}

extension SQLiteConnection {
    /// Install the provided ``SQLiteCollation`` on the connection.
    ///
    /// - Parameter collation: The collation to install.
    /// - Returns: A future indicating completion of the install operation.
    public func install(collation: SQLiteCollation) -> EventLoopFuture<Void> {
        self.logger.trace("Adding collation \(collation.name)")
        return self.threadPool.runIfActive(eventLoop: self.eventLoop) {
            try collation.install(in: self)
        }
    }

    /// Install the provided ``SQLiteCollation`` on the connection.
    ///
    /// - Parameter collation: The collation to install.
    public func install(collation: SQLiteCollation) async throws {
        self.logger.trace("Adding collation \(collation.name)")
        return try await self.threadPool.runIfActive {
            try collation.install(in: self)
        }
    }
}
