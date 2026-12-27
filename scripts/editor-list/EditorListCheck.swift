import AppKit

/// Compiled only in the temporary application created by check.py.
@MainActor final class EditorListCheck {
    private var failures = 0
    private let tolerance: CGFloat = 1

    private func check(_ condition: Bool, _ label: String) {
        if !condition {
            failures += 1
            print("FAIL", label)
        }
    }

    static func run() async {
        let test = EditorListCheck()
        do {
            try await test.exercise()
        } catch {
            print("SETUP FAILED", error)
            exit(2)
        }
        print("LIST RESULT failures", test.failures)
        exit(test.failures == 0 ? 0 : 1)
    }

    private enum Setup: Error {
        case isolation, launch, importFailed, window, table, geometry, initialSelection
    }

    private func exercise() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let home = env["HOME"], env["CFFIXED_USER_HOME"] == home,
            ProductPaths.current.supportRoot.resolvingSymlinksInPath().path.hasPrefix(
                URL(fileURLWithPath: home).resolvingSymlinksInPath().path + "/"),
            Bundle.main.bundleIdentifier == "com.wirdschonsoftware.wupsy.listtest",
            let scale = WupsyInterfaceScale(rawValue: Int(env["LIST_SCALE"] ?? "") ?? 0)
        else { throw Setup.isolation }
        guard WupsyAppearance.shared.scale == scale else { throw Setup.geometry }
        UserDefaults.standard.set([1997.0, 666.0], forKey: WSSEditorWindowSize.key)
        NSApp.setActivationPolicy(.accessory)
        try await Task.sleep(for: .milliseconds(700))
        guard let library = WupsyDelegate.listLibrary,
            let coordinator = WupsyDelegate.editorCoordinator
        else { throw Setup.launch }
        let extended = env["LIST_EXTENDED"] == "1"
        for scene in ["40-U", "40-L"] {
            let folder = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
                scene)
            var imported: UUID?
            library.importURLs([folder], onSuccess: { imported = $0 })
            for _ in 0..<120 where imported == nil { try await Task.sleep(for: .milliseconds(100)) }
            guard let id = imported else { throw Setup.importFailed }
            for high in extended ? [false, true] : [false] {
                try await coordinator.open(wallpaperID: id)
                guard
                    let window = NSApp.windows.first(where: {
                        WSSEditorCoordinator.document(in: $0)?.project.handle.id == id
                    }), let doc = WSSEditorCoordinator.document(in: window),
                    let controller = window.windowController as? WSSEditorWindowController
                else { throw Setup.window }
                let size =
                    high ? NSSize(width: 1400, height: 900) : NSSize(width: 1997, height: 600)
                print("INITIAL", window.frame)
                window.setContentSize(size)
                if high {
                    try await Task.sleep(for: .milliseconds(500))
                    guard let table = findTable(window.contentView!) else { throw Setup.table }
                    table.selectRowIndexes([3], byExtendingSelection: false)
                    doc.finishListSelection()
                }
                try await Task.sleep(for: .milliseconds(650))
                print(
                    "CASE", scene, controller.appearance.scale.rawValue,
                    window.contentView!.bounds.size,
                    Bundle.main.preferredLocalizations)
                guard controller.appearance.scale == scale,
                    abs(window.contentView!.bounds.width - size.width) <= tolerance,
                    abs(window.contentView!.bounds.height - size.height) <= tolerance
                else { throw Setup.geometry }
                try await verify(window, doc, offset: high ? 1 : 0)
                coordinator.close(wallpaperID: id)
                try await Task.sleep(for: .milliseconds(350))
            }
        }
    }

    private func findTable(_ view: NSView) -> NSTableView? {
        if let table = view as? NSTableView, table.numberOfRows == 40 { return table }
        for child in view.subviews {
            if let table = findTable(child) { return table }
        }
        return nil
    }

    private func verify(_ window: NSWindow, _ doc: WSSEditorDocument, offset: Int) async throws {
        guard let root = window.contentView, let table = findTable(root),
            let scroll = table.enclosingScrollView
        else { throw Setup.table }
        let clip = scroll.contentView
        let ids = doc.displayedStructureRows.map(\.id)
        let index = table.numberOfRows - 1 - offset
        print("START", table.selectedRow, doc.selection as Any, clip.bounds)
        guard offset == 0 || table.selectedRow == 3, ids.count == 40,
            ids[index] == .layer(doc.identity.layers[offset].id),
            doc.selection != ids[index], let original = doc.selection,
            table.selectedRow == ids.firstIndex(of: original)
        else { throw Setup.initialSelection }

        // Traverse overlapping viewports so AppKit has measured the intermediate rows.
        for _ in 0..<40 {
            let y = min(table.bounds.height - clip.bounds.height, clip.bounds.minY + 93)
            if y <= clip.bounds.minY { break }
            clip.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(clip)
            try await Task.sleep(for: .milliseconds(45))
        }
        try await Task.sleep(for: .milliseconds(300))
        let before = clip.bounds
        let height = table.bounds.height
        let row = table.rect(ofRow: index)
        print(
            "BEFORE", ObjectIdentifier(table), ids, original, table.selectedRow, height, before, row
        )
        guard before.insetBy(dx: -tolerance, dy: -tolerance).contains(row),
            abs(before.maxY - height) <= tolerance, before.minY > tolerance,
            doc.selection == original
        else { throw Setup.geometry }
        try await Task.sleep(for: .milliseconds(100))
        guard abs(clip.bounds.minY - before.minY) <= tolerance,
            abs(clip.bounds.height - before.height) <= tolerance,
            abs(table.bounds.height - height) <= tolerance
        else { throw Setup.geometry }

        // Never ask the table for rows from within a layout notification.
        let center = NotificationCenter.default
        clip.postsBoundsChangedNotifications = true
        table.postsFrameChangedNotifications = true
        var origins = [before.minY]
        var heights = [height]
        let bounds = center.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
        ) { _ in
            MainActor.assumeIsolated { origins.append(clip.bounds.minY) }
        }
        let frames = center.addObserver(
            forName: NSView.frameDidChangeNotification, object: table, queue: .main
        ) { _ in
            MainActor.assumeIsolated { heights.append(table.frame.height) }
        }
        defer {
            center.removeObserver(bounds)
            center.removeObserver(frames)
        }
        print("VISIBLE", table.rows(in: table.visibleRect))
        window.makeFirstResponder(table)
        table.selectRowIndexes([index], byExtendingSelection: false)
        doc.finishListSelection()
        print("SYNC", table.rows(in: table.visibleRect), table.selectedRow, clip.bounds)
        for _ in 0..<10 where doc.selection != ids[index] {
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(850))
        let after = clip.bounds
        let finalRow = table.rect(ofRow: index)
        print(
            "AFTER", ObjectIdentifier(table), doc.selection as Any, table.selectedRow,
            table.bounds.height, after, finalRow, "origins", origins, "heights", heights)
        check(doc.selection == ids[index], "document selection")
        check(table.selectedRowIndexes == IndexSet(integer: index), "native selection")
        check(
            table.visibleRect.insetBy(dx: -tolerance, dy: -tolerance).contains(finalRow),
            "visibility")
        check(abs(after.minY - before.minY) <= tolerance, "scroll position")
        check(origins.allSatisfy { abs($0 - before.minY) <= tolerance }, "transient scroll")
        check(abs(table.bounds.height - height) <= tolerance, "table height")
        check(findTable(window.contentView!) === table, "table identity")
        check(doc.displayedStructureRows.map(\.id) == ids, "ordered IDs")
    }
}
