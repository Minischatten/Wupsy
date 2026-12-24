#include "WupsyTestStart.h"

// Defined in Tests/WupsyTests/TestTemporaryFolder.swift.
extern void wupsy_prepare_tests(void);

void wupsy_test_start_is_linked(void) {}

// XCTest offers no hook that runs once before every test class in every test process.
__attribute__((constructor)) static void start(void) { wupsy_prepare_tests(); }
