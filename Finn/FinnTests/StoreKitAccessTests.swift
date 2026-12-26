#if targetEnvironment(simulator)
import Foundation
import StoreKit
import StoreKitTest
import Testing
@testable import Finn

/// Xcode's local storefront only. The simulator can read the source catalog on the Mac.
@MainActor
struct StoreKitAccessTests {
    @Test func localSubscriptionLifecycle() async throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("TestConfig.storekit")
        let session = try SKTestSession(contentsOf: file)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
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
            for _ in 0 ..< 50 {
                var present = false
                for await _ in Transaction.currentEntitlements(for: id) {
                    present = true
                }
                if present == active { return }
                try await Task.sleep(for: .milliseconds(100))
            }
            Issue.record("StoreKit did not update \(id) to active=\(active)")
        }

        let gate = access()
        #expect(await !gate.allowsNewWorkout(at: .now))
        for plan in [CoachPlan.trial, .weekly, .annual] {
            let transaction = try await session.buyProduct(identifier: plan.productID)
            #expect(transaction.environment == .xcode)
            if plan == .trial {
                #expect(transaction.offer?.type == .introductory)
            }
            try await waitForEntitlement(plan.productID, active: true)
            await gate.refresh()
            #expect(gate.isSubscribed)
            let restored = access()
            await restored.refresh()
            #expect(restored.isSubscribed)
            try session.disableAutoRenewForTransaction(identifier: UInt(transaction.id))
            await gate.refresh()
            #expect(gate.isSubscribed)
            try session.expireSubscription(productIdentifier: plan.productID)
            try await waitForEntitlement(plan.productID, active: false)
            #expect(await !gate.allowsNewWorkout(at: .now))
            #expect(!gate.isSubscribed)
        }

        // A catalog entry outside the three plans offered by Finn must not unlock Coach+.
        let other = try await session.buyProduct(identifier: "ai.mwm.build.challenge.team.08.monthly.07.ft.06.99")
        try await waitForEntitlement(other.productID, active: true)
        await gate.refresh()
        #expect(!gate.isSubscribed)
    }
}
#endif
