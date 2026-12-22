import XCTest
@testable import Redirect

/// The app must read what the server sends for automatic saving.
final class AutosaveTests: XCTestCase {
    private let serverJSON = """
    {"mode":"linked_savings","account":{"id":"acc_savings","name":"Plaid Saving","mask":"1111","subtype":"savings"},
     "balanceCents":120000,"balanceAsOf":"2026-12-21T12:00:00.000Z","awaitingTransferCents":7500,"redirectedCents":0,
     "lastWithdrawal":null,
     "autosave":{"available":true,"canRunNow":true,"enabled":true,"consentVersion":"2026-12-21",
       "fromAccount":{"id":"acc_checking","name":"Plaid Checking","mask":"0000"},
       "nextSweepAt":"2026-12-25T15:00:00.000Z","queuedCents":7500,"inTransitCents":0,
       "lastSweep":{"amountCents":5000,"status":"completed","note":null,"date":"2026-12-18T15:05:00.000Z"}}}
    """

    func testDecodesAutosave() throws {
        let summary = try JSONDecoder().decode(VaultSummary.self, from: Data(serverJSON.utf8))
        let autosave = try XCTUnwrap(summary.autosave)
        XCTAssertTrue(autosave.enabled)
        XCTAssertEqual(autosave.queuedCents, 7500)
        XCTAssertEqual(autosave.fromAccount?.label, "Plaid Checking ••0000")
        XCTAssertEqual(autosave.lastSweep?.status, "completed")
        XCTAssertEqual(autosave.nextSweepDate, ISO8601DateFormatter().date(from: "2026-12-25T15:00:00Z"))
    }

    func testOlderServerWithoutAutosave() throws {
        let json = """
        {"mode":"linked_savings","account":null,"balanceCents":null,"balanceAsOf":null,
         "awaitingTransferCents":0,"redirectedCents":0,"lastWithdrawal":null}
        """
        let summary = try JSONDecoder().decode(VaultSummary.self, from: Data(json.utf8))
        XCTAssertNil(summary.autosave)
    }

    func testConsentVersionMatchesServer() {
        // Bump both together: backend/src/services/autosave.ts AUTOSAVE_CONSENT_VERSION.
        XCTAssertEqual(VaultModel.autosaveConsentVersion, "2026-12-21")
    }
}

final class MoveNowTests: XCTestCase {
    func testDecodesMoveNowResult() throws {
        let json = """
        {"amountCents":5000,"fromAccount":{"id":"acc_checking","name":"Plaid Checking","mask":"0000"},
         "status":"declined","message":"there may not be enough in checking right now.",
         "autosave":{"available":true,"canRunNow":false,"oneTimeMinCents":1000,"hasLegalName":true,"enabled":false,
           "consentVersion":"2026-12-21","fromAccount":null,"nextSweepAt":"2026-12-25T15:00:00.000Z",
           "queuedCents":5000,"inTransitCents":0,"lastSweep":{"amountCents":5000,"status":"skipped",
           "note":"there may not be enough in checking right now.","date":"2026-12-22T01:00:00.000Z","kind":"once"}}}
        """
        let result = try JSONDecoder().decode(MoveNowResult.self, from: Data(json.utf8))
        XCTAssertEqual(result.status, "declined")
        XCTAssertEqual(result.fromAccount.label, "Plaid Checking ••0000")
        XCTAssertEqual(result.autosave.oneTimeMinCents, 1000)
        XCTAssertEqual(result.autosave.lastSweep?.kind, "once")
    }
}
