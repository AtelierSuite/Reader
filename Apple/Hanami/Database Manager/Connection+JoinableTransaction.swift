import Foundation
@preconcurrency import SQLite

nonisolated extension Connection {

    private var joinableTransactionKey: String {
        "Hanami.JoinableTransaction.\(ObjectIdentifier(self).hashValue)"
    }

    /// SQLite refuses a transaction inside another, so a batch that calls
    /// helpers with their own transactions runs them inside the open one.
    func joinableTransaction(_ block: () throws -> Void) throws {
        let key = joinableTransactionKey
        guard Thread.current.threadDictionary[key] == nil else {
            try block()
            return
        }
        try transaction {
            let threadDictionary = Thread.current.threadDictionary
            threadDictionary[key] = true
            defer { threadDictionary.removeObject(forKey: key) }
            try block()
        }
    }
}
