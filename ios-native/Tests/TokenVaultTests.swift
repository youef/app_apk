import XCTest
@testable import AlEzzTV

final class TokenVaultTests: XCTestCase {
    func testSaveUpdatesExistingTokenAndClearRemovesIt() throws {
        let vault = TokenVault(service: "com.youef.alezz.tv.tests.\(UUID().uuidString)")
        defer { vault.clear() }

        try vault.save("first-token", account: "refresh")
        XCTAssertEqual(vault.read("refresh"), "first-token")

        try vault.save("rotated-token", account: "refresh")
        XCTAssertEqual(vault.read("refresh"), "rotated-token")

        vault.clear()
        XCTAssertNil(vault.read("refresh"))
    }
}
