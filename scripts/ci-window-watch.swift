// Read-only window inventory of one process, for CI diagnostics.
//
//   ci-window-watch <process name> <state folder> <interval s> <report regex> <label>
//
// Polls CGWindowListCopyWindowInfo and never touches a window: it does not close,
// order, minimize or activate anything and needs no permission. Each window is
// attributed to the tests that started between the poll before it appeared and
// the poll that first saw it (lines "<epoch> <Module.Class.test>" appended to
// <state>/tests by ci-test-diagnostics.sh). It prints a count after every test
// class, a full inventory when the first test matching <report regex> starts, and
// a summary when <state>/stop appears. Minimized and ordered-out windows look the
// same here (layer 0, not on screen).
import CoreGraphics
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = CommandLine.arguments
guard arguments.count == 6, let interval = Double(arguments[3]), interval > 0,
    let report = try? NSRegularExpression(pattern: arguments[4])
else {
    FileHandle.standardError.write(
        "usage: ci-window-watch <process> <state> <interval> <report regex> <label>\n".data(
            using: .utf8)!)
    exit(64)
}
let owner = arguments[1]
let state = URL(fileURLWithPath: arguments[2], isDirectory: true)
let label = arguments[5]

struct Window {
    var layer: Int
    var onscreen: Bool
    var alpha: Double
    var size: String
    var name: String
    var origin: String  // test classes during which the window appeared
}

func classOf(_ test: String) -> String {
    let parts = test.split(separator: ".")
    return parts.count >= 2 ? String(parts[parts.count - 2]) : test
}

var known: [CGWindowID: Window] = [:]
var pid: Int32 = 0
var offset = 0
var current = ""  // last started test
var reported = false
var lastClass = ""
var createdInClass = 0
var closedInClass = 0
var peak = (total: 0, normalOn: 0)
var createdByOrigin: [String: Int] = [:]

/// Tests started since the previous poll, oldest first.
func newTests() -> [String] {
    guard let handle = try? FileHandle(forReadingFrom: state.appendingPathComponent("tests")) else {
        return []
    }
    defer { try? handle.close() }
    try? handle.seek(toOffset: UInt64(offset))
    let data = handle.readDataToEndOfFile()
    guard let end = data.lastIndex(of: 10) else { return [] }
    offset += end + 1
    return String(decoding: data[..<end], as: UTF8.self).split(separator: "\n").compactMap {
        line in
        let parts = line.split(separator: " ", maxSplits: 1)
        return parts.count == 2 ? String(parts[1]) : nil
    }
}

func counts() -> (
    total: Int, normalOn: Int, normalOff: Int, otherOn: Int, otherOff: Int, alpha0: Int
) {
    var c = (total: 0, normalOn: 0, normalOff: 0, otherOn: 0, otherOff: 0, alpha0: 0)
    for window in known.values {
        c.total += 1
        if window.layer == 0 {
            if window.onscreen { c.normalOn += 1 } else { c.normalOff += 1 }
        } else if window.onscreen {
            c.otherOn += 1
        } else {
            c.otherOff += 1
        }
        if window.alpha == 0 { c.alpha0 += 1 }
    }
    return c
}

func describe() -> String {
    let c = counts()
    return
        "total=\(c.total) normal-on=\(c.normalOn) normal-off=\(c.normalOff) other-on=\(c.otherOn) other-off=\(c.otherOff) alpha0=\(c.alpha0)"
}

func clock() -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss"
    return formatter.string(from: Date())
}

func inventory(_ title: String) {
    print("DIAG-WIN-REPORT \(clock()) \(label) \(title): pid=\(pid) \(describe())")
    // Grouped: what the first editing session would see as visible normal windows.
    var groups: [String: [String: Int]] = [:]
    for window in known.values {
        let kind =
            window.layer == 0
            ? (window.onscreen ? "normal-on" : "normal-off")
            : (window.onscreen ? "layer\(window.layer)-on" : "layer\(window.layer)-off")
        groups[window.origin, default: [:]][kind, default: 0] += 1
    }
    for origin in groups.keys.sorted() {
        let kinds = groups[origin]!.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        print("DIAG-WIN-ORIGIN \(label) \(origin): \(kinds.joined(separator: " "))")
    }
    for (id, window) in known.sorted(by: { $0.key < $1.key }).prefix(80) {
        print(
            "DIAG-WIN-ITEM \(label) id=\(id) layer=\(window.layer) on=\(window.onscreen ? 1 : 0) alpha=\(String(format: "%.2f", window.alpha)) size=\(window.size) origin=\(window.origin)\(window.name.isEmpty ? "" : " name=\(window.name)")"
        )
    }
    if known.count > 80 { print("DIAG-WIN-ITEM \(label) ... \(known.count - 80) more") }
}

func poll() {
    let started = newTests()
    let classes = ([current] + started).filter { !$0.isEmpty }.map(classOf)
    var unique: [String] = []
    for name in classes where !unique.contains(name) { unique.append(name) }
    let origin = unique.isEmpty ? "(before tests)" : unique.joined(separator: "+")
    if let last = started.last { current = last }

    let list =
        (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
    var seen: [CGWindowID: Window] = [:]
    var owners: Set<Int32> = []
    for info in list where (info[kCGWindowOwnerName as String] as? String) == owner {
        guard let id = info[kCGWindowNumber as String] as? CGWindowID else { continue }
        let ownerPID = (info[kCGWindowOwnerPID as String] as? Int32) ?? 0
        owners.insert(ownerPID)
        let bounds = info[kCGWindowBounds as String] as? [String: Double] ?? [:]
        let previous = known[id]
        seen[id] = Window(
            layer: info[kCGWindowLayer as String] as? Int ?? 0,
            onscreen: info[kCGWindowIsOnscreen as String] as? Bool ?? false,
            alpha: info[kCGWindowAlpha as String] as? Double ?? 1,
            size: "\(Int(bounds["Width"] ?? 0))x\(Int(bounds["Height"] ?? 0))",
            name: info[kCGWindowName as String] as? String ?? "",
            origin: previous?.origin ?? origin)
    }
    // Before the process starts and after it ended, the last inventory stays.
    if owners.isEmpty { return }
    if let only = owners.first, owners.count == 1, only != pid {
        if pid != 0 { print("DIAG-WIN \(clock()) \(label): new \(owner) process \(only)") }
        pid = only
        known = [:]
        reported = false
    }
    let created = seen.keys.filter { known[$0] == nil }
    for id in created { createdByOrigin[seen[id]!.origin, default: 0] += 1 }
    createdInClass += created.count
    closedInClass += known.keys.filter { seen[$0] == nil }.count
    known = seen
    let c = counts()
    peak = (max(peak.total, c.total), max(peak.normalOn, c.normalOn))

    let currentClass = current.isEmpty ? "" : classOf(current)
    if currentClass != lastClass {
        if !lastClass.isEmpty {
            print(
                "DIAG-WIN \(clock()) \(label) after \(lastClass): \(describe()) created=\(createdInClass) closed=\(closedInClass)"
            )
        }
        lastClass = currentClass
        createdInClass = 0
        closedInClass = 0
    }
    if !reported, !current.isEmpty,
        report.firstMatch(in: current, range: NSRange(current.startIndex..., in: current)) != nil
    {
        reported = true
        inventory("at start of \(current)")
    }
}

let stop = state.appendingPathComponent("stop")
print("DIAG-WIN \(clock()) \(label): watching windows of \(owner) every \(interval) s (read only)")
while !FileManager.default.fileExists(atPath: stop.path) {
    poll()
    usleep(useconds_t(interval * 1_000_000))
}
inventory("at end (last poll while the process ran)")
print("DIAG-WIN \(clock()) \(label) peak: total=\(peak.total) normal-on=\(peak.normalOn)")
for (origin, count) in createdByOrigin.sorted(by: { $0.value > $1.value }).prefix(40) {
    print("DIAG-WIN-CREATED \(label) \(origin): \(count)")
}
