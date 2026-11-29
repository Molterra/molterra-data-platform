import XCTest
@testable import MolterraMobileCore

final class APIQueryTests: XCTestCase {
    func testTrailingBaseSlashRetainsPrefixAndEncodedQuery() throws {
        let route = "/notes/line%2Fitem?q=R%26D%20%2B%20%231"
        for configured in ["https://consumer.test/team%20one", "https://consumer.test/team%20one/", "https://consumer.test/team%20one//"] {
            let base = try XCTUnwrap(URL(string: configured))
            let url = try XCTUnwrap(APIQuery.url(base: base, path: route))
            XCTAssertEqual(url.absoluteString, "https://consumer.test/team%20one" + route)
            XCTAssertEqual(base.absoluteString, configured)
        }
    }

    func testBaseAtRootAndInvalidRoutes() throws {
        for configured in ["https://consumer.test", "https://consumer.test/"] {
            let base = try XCTUnwrap(URL(string: configured))
            XCTAssertEqual(APIQuery.url(base: base, path: "/api/notes")?.absoluteString, "https://consumer.test/api/notes")
        }
        let base = try XCTUnwrap(URL(string: "https://consumer.test/"))
        XCTAssertNil(APIQuery.url(base: base, path: "//other.test/api/notes"))
        XCTAssertNil(APIQuery.url(base: base, path: "api/notes"))
    }
}
