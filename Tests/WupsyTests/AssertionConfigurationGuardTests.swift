import XCTest

@testable import Wupsy

/// Fails if a compiler configuration disabled Swift assertions or the standard library
/// debug checks. This protects the optimized test build (`-Xswiftc -O -Xswiftc
/// -assert-config -Xswiftc Debug`) and every other build of the tests.
///
/// Evidence without crashing: an `assert` condition with a controlled side effect is
/// evaluated only if assertions are active, and XCTest checks the side effect. No assertion
/// ever fails here. The test module and the product module are checked independently,
/// because each is compiled with its own flags and a per-module setting could disable one.
///
/// `_isDebugAssertConfiguration()` is a public but underscored standard library function.
/// It is true only in the debug assert configuration; with plain `-O` it is false, and
/// the bounds checks of the unsafe buffer pointers are then gone. The compiler option
/// `-assert-config` is not a guaranteed interface: repeat these tests and the safety
/// counter-checks in docs/analysis/CI-Analyse-0c86ac3.md after every toolchain change.
final class AssertionConfigurationGuardTests: XCTestCase {
    private static let hint =
        "Use -Xswiftc -O -Xswiftc -assert-config -Xswiftc Debug together, never plain -O or "
        + "-Ounchecked, for both modules (CONTRIBUTING.md, optimized test build)."

    func testAssertionsAreEvaluatedInTheTestModule() {
        var evaluated = false
        assert(
            {
                evaluated = true
                return true
            }())
        XCTAssertTrue(
            evaluated, "assert() is compiled out of the test module. " + Self.hint)
        XCTAssertTrue(
            _isDebugAssertConfiguration(),
            "Standard library debug checks are off in the test module. " + Self.hint)
    }

    func testAssertionsAreEvaluatedInTheProductModule() {
        XCTAssertTrue(
            AssertionConfigurationProbe.assertionsEvaluate(),
            "assert() is compiled out of the Wupsy module. " + Self.hint)
        XCTAssertTrue(
            AssertionConfigurationProbe.standardLibraryDebugChecksEnabled,
            "Standard library debug checks are off in the Wupsy module. " + Self.hint)
    }
}
