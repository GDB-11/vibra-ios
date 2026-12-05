import Foundation
import Testing

@testable import Store

struct IdempotencyLedgerTests {
    @Test func theKeySurvivesARestart() async throws {
        // La carpeta lleva un espacio, como "Application Support".
        let url = temporaryLedgerURL()
        let first = try await IdempotencyLedger(fileURL: url).key(accountID: currentUser, transaction: "1|a")
        let second = try await IdempotencyLedger(fileURL: url).key(accountID: currentUser, transaction: "1|a")

        #expect(first == second)
    }

    @Test func otherAccountOrOtherDataGetsAnotherKey() async throws {
        let ledger = IdempotencyLedger(fileURL: temporaryLedgerURL())

        let keys = [
            try await ledger.key(accountID: currentUser, transaction: "1|a"),
            try await ledger.key(accountID: otherUser, transaction: "1|a"),
            try await ledger.key(accountID: currentUser, transaction: "1|b")
        ]

        #expect(Set(keys).count == 3)
    }

    @Test func anUnreadableFileIsReplaced() async throws {
        let url = temporaryLedgerURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("no es JSON".utf8).write(to: url)

        let first = try await IdempotencyLedger(fileURL: url).key(accountID: currentUser, transaction: "1|a")
        let second = try await IdempotencyLedger(fileURL: url).key(accountID: currentUser, transaction: "1|a")

        #expect(first == second)
    }
}
