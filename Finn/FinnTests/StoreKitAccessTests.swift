#if targetEnvironment(simulator)
import Foundation
import StoreKit
import StoreKitTest
import Testing
import UIKit
import XCTest
@testable import Finn

/// Xcode's local storefront only. The simulator can read the source catalog on the Mac.
@MainActor
private func localStore() throws -> SKTestSession {
    let file = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("TestConfig.storekit")
    let session = try SKTestSession(contentsOf: file)
    session.resetToDefaultState()
    session.disableDialogs = true
    session.clearTransactions()
    return session
}

/// On a new simulator the test store accepts purchases before the host app sees its
/// catalog. CI runs this check in its own process before exercising the app's StoreKit APIs.
final class StoreKitCatalogTests: XCTestCase {
    @MainActor
    func testCatalogProvidesIntroductoryOffer() async throws {
        let session = try localStore()
        defer {
            session.clearTransactions()
            session.resetToDefaultState()
        }
        let trial = try await session.buyProduct(identifier: CoachPlan.trial.productID)
        XCTAssertEqual(trial.environment, .xcode)
        XCTAssertEqual(trial.productID, CoachPlan.trial.productID)
        XCTAssertEqual(trial.offer?.type, .introductory)
        XCTAssertEqual(trial.price, 0)
        await trial.finish()
    }
}

@MainActor
struct StoreKitAccessTests {
    @Test func localSubscriptionLifecycle() async throws {
        let session = try localStore()
        defer {
            session.clearTransactions()
            session.resetToDefaultState()
        }

        let suite = "FinnStoreKit-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = FinnPreferences(defaults: defaults)
        preferences.lastFreeWorkout = .now
        func access() -> WorkoutAccess {
            WorkoutAccess(preferences: preferences, limitsFreeWorkouts: true)
        }

        // StoreKitTest changes the storefront before currentEntitlements reflects the update.
        func waitForEntitlement(_ id: String, active: Bool) async throws {
            for _ in 0 ..< 150 {
                var present = false
                for await _ in Transaction.currentEntitlements(for: id) {
                    present = true
                }
                if present == active { return }
                try await Task.sleep(for: .milliseconds(100))
            }
            Issue.record("StoreKit did not update \(id) to active=\(active)")
        }

        // A test session can accept simulated purchases before the app sees its catalog.
        // Confirm the app and test process are using the same storefront first.
        let ids = CoachPlan.allCases.map(\.productID)
        var storefront = [Product]()
        for _ in 0 ..< 30 {
            storefront = try await Product.products(for: ids)
            if Set(storefront.map(\.id)) == Set(ids) { break }
            try await Task.sleep(for: .milliseconds(500))
        }
        try #require(Set(storefront.map(\.id)) == Set(ids))
        let weekly = try #require(storefront.first { $0.id == CoachPlan.weekly.productID })
        let trial = try #require(storefront.first { $0.id == CoachPlan.trial.productID })
        let offer = try #require(trial.subscription?.introductoryOffer)
        #expect(PaywallView.isTwoWeekFreeTrial(offer))

        let gate = access()
        #expect(await !gate.allowsNewWorkout(at: .now))
        for plan in [CoachPlan.trial, .weekly, .annual] {
            let transaction = try await session.buyProduct(identifier: plan.productID)
            try #require(transaction.environment == .xcode)
            if plan == .trial {
                #expect(transaction.offer?.type == .introductory)
            }
            try await waitForEntitlement(plan.productID, active: true)
            await gate.refresh()
            #expect(gate.isSubscribed)
            let restored = access()
            await restored.refresh()
            #expect(restored.isSubscribed)
            await transaction.finish()
            try session.disableAutoRenewForTransaction(identifier: UInt(transaction.id))
            await gate.refresh()
            #expect(gate.isSubscribed)
            try session.expireSubscription(productIdentifier: plan.productID)
            try await waitForEntitlement(plan.productID, active: false)
            #expect(await !gate.allowsNewWorkout(at: .now))
            #expect(!gate.isSubscribed)
        }

        // Isolate the error cases from recently expired subscriptions in the same group.
        session.clearTransactions()
        try #require(session.allTransactions().isEmpty)
        // Under load the simulator can start the test host before UIKit connects its window.
        // Keep the purchase assertions on a real window scene, even during a cold launch.
        func purchaseScene() -> UIWindowScene? {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        }
        for _ in 0 ..< 150 {
            if purchaseScene() != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let scene = try #require(purchaseScene())
        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
        try #require(await session.simulatedError(forAPI: .purchase) != nil)
        do {
            let result = try await weekly.purchase(confirmIn: scene)
            if case .userCancelled = result {
                #expect(await !gate.allowsNewWorkout(at: .now))
            } else {
                if case .pending = result {
                    Issue.record("The cancelled purchase became pending")
                } else {
                    Issue.record("The cancelled purchase returned a transaction")
                }
            }
        } catch StoreKitError.userCancelled {
            #expect(await !gate.allowsNewWorkout(at: .now))
        }
        try await session.setSimulatedError(.generic(.notAvailableInStorefront), forAPI: .purchase)
        try #require(await session.simulatedError(forAPI: .purchase) != nil)
        do {
            _ = try await weekly.purchase(confirmIn: scene)
            Issue.record("The unavailable product did not report a purchase error")
        } catch StoreKitError.notAvailableInStorefront {
            #expect(await !gate.allowsNewWorkout(at: .now))
        }
        try await session.setSimulatedError(nil, forAPI: .purchase)

        // A pending or declined Ask to Buy request is not an entitlement.
        session.askToBuyEnabled = true
        let request = try await weekly.purchase(confirmIn: scene)
        guard case .pending = request else {
            Issue.record("Expected Ask to Buy to remain pending")
            return
        }
        #expect(await !gate.allowsNewWorkout(at: .now))
        let pending = try #require(session.allTransactions().first { $0.pendingAskToBuyConfirmation })
        try session.declineAskToBuyTransaction(identifier: pending.identifier)
        #expect(await !gate.allowsNewWorkout(at: .now))
        session.askToBuyEnabled = false
        session.clearTransactions()

        // A catalog entry outside the three plans offered by Finn must not unlock Coach+.
        let other = try await session.buyProduct(identifier: "ai.mwm.build.challenge.team.08.monthly.07.ft.06.99")
        try await waitForEntitlement(other.productID, active: true)
        await gate.refresh()
        #expect(!gate.isSubscribed)
        await other.finish()
    }
}
#endif
