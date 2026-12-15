import XCTest

final class AppJourneyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLoginFormHasAccessibleFieldsAndValidatesRequiredCredentials() {
        let app = launchApp(authenticated: false)
        let username = app.textFields["login.username"]
        let password = app.secureTextFields["login.password"]
        let submit = app.buttons["login.submit"]

        XCTAssertTrue(username.waitForExistence(timeout: 10))
        XCTAssertTrue(password.exists)
        XCTAssertTrue(submit.exists)
        XCTAssertFalse(submit.isEnabled)

        username.tap()
        username.typeText("sample-user")
        password.tap()
        password.typeText("sample-password")
        XCTAssertTrue(submit.isEnabled)
    }

    func testDownloadsCanBeOpenedWithoutSigningIn() {
        let app = launchApp(authenticated: false)
        let downloadsButton = app.buttons["login.downloads"]
        XCTAssertTrue(downloadsButton.waitForExistence(timeout: 10))
        downloadsButton.tap()

        XCTAssertTrue(app.staticTexts["تنزيلاتك"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["لا توجد تنزيلات حالياً"].exists)
        XCTAssertTrue(app.buttons["إغلاق"].exists)
    }

    func testSignedInUserCanOpenContentAccountAndSettings() {
        let app = launchApp(authenticated: true)
        let featuredContent = app.buttons["content.featured"]
        XCTAssertTrue(featuredContent.waitForExistence(timeout: 10))
        featuredContent.tap()

        XCTAssertTrue(app.staticTexts["ليلة في العز"].waitForExistence(timeout: 5))
        app.buttons["إغلاق التفاصيل"].tap()
        app.buttons["tab.more"].tap()

        app.buttons["more.الملف الشخصي"].tap()
        XCTAssertTrue(app.navigationBars["حسابي"].waitForExistence(timeout: 5))
        app.buttons["profile.close"].tap()

        app.buttons["more.الإعدادات"].tap()
        XCTAssertTrue(app.navigationBars["الإعدادات"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["settings.dark-mode"].exists)
    }

    func testHomeExposesFeaturedPlaybackAndLiveMoodFilter() {
        let app = launchApp(authenticated: true)

        XCTAssertTrue(app.buttons["content.featured.play"].waitForExistence(timeout: 10))
        let liveMood = app.buttons["تصنيف مباشر"]
        XCTAssertTrue(liveMood.exists)
        liveMood.tap()
        XCTAssertTrue(app.buttons["شاهد قناة قناة العز الآن"].waitForExistence(timeout: 5))
    }

    private func launchApp(authenticated: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments.append(authenticated ? "--ui-testing-authenticated" : "--ui-testing")
        app.launch()
        return app
    }
}
