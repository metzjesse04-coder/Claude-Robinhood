import XCTest
@testable import Redirect

final class ProtectionGuideTests: XCTestCase {

    func testStateSearchLinkIsEncoded() {
        let url = ProtectionChecklist.stateSearchURL(for: "New York")
        XCTAssertEqual(url.host, "www.google.com")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "q" }?.value
        XCTAssertEqual(query, "New York official gambling voluntary self-exclusion program")
        XCTAssertFalse(url.absoluteString.contains(" "))
    }

    func testStateListCoversAllStatesAndDC() {
        XCTAssertEqual(ProtectionChecklist.states.count, 51)
        XCTAssertEqual(Set(ProtectionChecklist.states).count, 51)
    }
}
