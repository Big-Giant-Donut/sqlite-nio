import NIOConcurrencyHelpers
import VaporCSQLite

extension SQLiteConnection {
    /// Abort the statement currently running on the connection, which then fails with
    /// ``SQLiteError/Reason/interrupt``.
    ///
    /// Safe to call from any thread, including while a statement runs on the connection's thread pool
    /// thread; it is deliberately synchronous and does not queue behind that statement. Calling it
    /// after ``close()`` has begun is a no-op: the handle is checked under the lock ``close()`` takes,
    /// because `sqlite3_interrupt()` must not be called on a connection that is closed or might close
    /// before it returns.
    ///
    /// The interrupt stays in effect until every running statement on the connection has finished, so a
    /// call with no statement running does nothing, and a call just as a statement completes may let
    /// that statement finish. An interrupted statement inside an explicit transaction may roll the whole
    /// transaction back.
    ///
    /// See https://sqlite.org/c3ref/interrupt.html
    public func interrupt() {
        self.handle.closeLock.withLock {
            guard let raw = self.handle.raw else { return }
            sqlite_nio_sqlite3_interrupt(raw)
        }
    }
}
