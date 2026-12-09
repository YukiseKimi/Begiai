import XCTest

/// A journey stops at its first failure, so the steps after it do not fail for the same cause.
class JourneyCase: XCTestCase {
    /// Set to `true` by any test that starts a Live Activity so `tearDown` cleans it up on failure.
    var cleansUpLiveActivities = false

    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        cleansUpLiveActivities = false
    }

    override func tearDown() {
        if cleansUpLiveActivities, testRun?.hasSucceeded == false {
            MainActor.assumeIsolated { LockScreen.endActivities() }
        }
        super.tearDown()
    }
}
