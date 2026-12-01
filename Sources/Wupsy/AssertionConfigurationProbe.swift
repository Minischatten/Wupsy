#if DEBUG
    /// Reports the assertion configuration the product module was compiled with.
    /// Debug builds only: the type does not exist in release builds.
    ///
    /// The optimized test build (`-O -assert-config Debug`, see CONTRIBUTING.md) must keep
    /// `assert` and the standard library debug checks. `AssertionConfigurationGuardTests`
    /// reads this probe so that a configuration that disables them in the product module
    /// fails the tests instead of silently weakening them. It changes no product behavior.
    enum AssertionConfigurationProbe {
        /// True if `assert(_:)` evaluates its condition in this module. The side effect inside
        /// the condition is the evidence; nothing here ever traps.
        static func assertionsEvaluate() -> Bool {
            var evaluated = false
            assert(
                {
                    evaluated = true
                    return true
                }())
            return evaluated
        }

        /// True if the standard library debug checks (for example the bounds checks of the
        /// unsafe buffer pointers) are active in code specialized into this module.
        /// `_isDebugAssertConfiguration()` is a public but underscored standard library
        /// function. It is true for the debug assert configuration and false for the release,
        /// fast (`-Ounchecked`) and plain `-O` configurations.
        static var standardLibraryDebugChecksEnabled: Bool { _isDebugAssertConfiguration() }
    }
#endif
