import XCTest
@testable import LockCore

final class SmokeTests: XCTestCase {
    func testModuleLoads() {
        XCTAssertFalse(LockCoreVersion.current.isEmpty)
    }
}
