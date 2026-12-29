import XCTest

final class SubscriptionAvailabilityUITests: XCTestCase {
    @MainActor
    func testUnavailableProductsOfferFinnFreeWithoutAPriceOrPurchaseButton() {
        let app = XCUIApplication()
        app.launchArguments = ["-finn-ui-paywall", "-finn-ui-no-storekit-products"]
        app.launch()

        XCTAssertTrue(app.buttons["plan.continueFree"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Finn Free"].exists)
        XCTAssertFalse(app.staticTexts["Price unavailable"].exists)
        XCTAssertFalse(app.buttons["plan.continue"].exists)
        XCTAssertTrue(app.buttons["plan.restore"].exists)
        XCTAssertTrue(app.buttons["plan.restore"].isEnabled)
        XCTAssertTrue(app.buttons["plan.weekly"].exists)
        XCTAssertTrue(app.buttons["plan.annual"].exists)
        XCTAssertFalse(app.buttons["plan.weekly"].isEnabled)
        XCTAssertFalse(app.buttons["plan.annual"].isEnabled)
    }

    @MainActor
    func testPlansFromSettingsUseTheSelectedTermsAndReturnToSettings() {
        continueAfterFailure = false
        for (language, weekly, annual, manage) in [
            ("en", "then weekly", "then yearly", "Manage subscription"),
            ("fr", "chaque semaine", "chaque année", "Gérer l’abonnement")
        ] {
            let app = XCUIApplication()
            app.launchArguments = ["-finn-ui-demo", "-finn-ui-demo-purchase", "-AppleLanguages", "(\(language))"]
            app.launch()
            let settings = app.buttons["home.account"]
            XCTAssertTrue(settings.waitForExistence(timeout: 10))
            settings.tap()
            let subscription = app.buttons["account.subscription"]
            XCTAssertTrue(subscription.waitForExistence(timeout: 8))
            attach(app, name: "\(language)-settings")
            subscription.tap()
            let week = app.buttons["plan.weekly"]
            XCTAssertTrue(week.waitForExistence(timeout: 8))
            XCTAssertTrue(app.buttons["plan.restore"].exists)
            week.tap()
            let terms = app.staticTexts["plan.terms"]
            XCTAssertTrue(terms.waitForExistence(timeout: 5))
            XCTAssertTrue(terms.label.contains(weekly), terms.label)
            attach(app, name: "\(language)-weekly")
            app.buttons["plan.annual"].tap()
            XCTAssertTrue(terms.label.contains(annual), terms.label)
            attach(app, name: "\(language)-annual")
            app.buttons["plan.continue"].tap()
            XCTAssertTrue(subscription.waitForExistence(timeout: 8))
            let active = NSPredicate(format: "value == %@", manage)
            let updated = XCTNSPredicateExpectation(predicate: active, object: subscription)
            XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 8), .completed)
            XCTAssertFalse(app.buttons["home.start"].exists)
            attach(app, name: "\(language)-subscribed")
            app.terminate()
        }
    }

    @MainActor private func attach(_ app: XCUIApplication, name: String) {
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = name
        capture.lifetime = .keepAlways
        add(capture)
    }
}
