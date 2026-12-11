import SwiftUI
import UniformTypeIdentifiers

struct WallpaperPlaylistView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playlist: WallpaperPlaylist
    let playlistID: UUID
    private var definition: PlaylistDefinition {
        playlist.definition(playlistID)
            ?? PlaylistDefinition(id: playlistID, name: ProductText.playlistDefault.text)
    }
    @Environment(\.controlActiveState) private var controlActiveState
    /// The highlighted row. It is only a mark: it starts nothing and is not saved.
    @State private var selection: UUID?
    @StateObject private var entryFocus = LibraryCollectionFocus()
    @State private var keyboardEntryID: UUID?
    @State private var dropTargetID: UUID?
    @State private var dropAtEnd = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(definition.name).font(.largeTitle.weight(.semibold))
                    Text(
                        definition.playbackMode == .shuffle
                            ? ProductText.playlistShuffleHint.text
                            : ProductText.playlistOrderHint.text
                    )
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(
                    ProductText.playlistEnable.text,
                    isOn: Binding(
                        get: { playlist.isSwitchedOn(playlistID) },
                        set: { enabled in
                            if enabled {
                                playlist.activatePlaylist(id: playlistID)
                            } else {
                                playlist.deactivatePlaylist(id: playlistID)
                            }
                        }
                    )
                )
                .toggleStyle(.switch)
                .disabled(!playlist.canSwitch(playlistID))
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { playlistControls }
                VStack(alignment: .leading, spacing: 12) { playlistControls }
            }
            if playlist.activePlaylistID != nil || playlist.pendingActivationID != nil
                || playlist.error != nil
            {
                Text(playlist.status).font(.callout)
                    .foregroundStyle(playlist.error == nil ? Color.secondary : Color.orange)
                    .accessibilityIdentifier("playlistStatus")
            }
            Text(
                ProductText.playlistRotationHint.text
            )
            .font(.callout).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 18) {
                GroupBox(ProductText.playlistOrder.text) {
                    Group {
                        if definition.wallpaperIDs.isEmpty {
                            ContentUnavailableView(
                                ProductText.playlistEmpty.text, systemImage: "list.number",
                                description: Text(ProductText.playlistAddHint.text))
                        } else {
                            ScrollViewReader { scroll in
                                ScrollView {
                                    LazyVStack(spacing: 6) {
                                        ForEach(
                                            Array(definition.wallpaperIDs.enumerated()),
                                            id: \.element
                                        ) { index, id in
                                            if let item = library.items.first(where: { $0.id == id }
                                            ) {
                                                playlistRow(item, index: index)
                                                    .dropDestination(for: PlaylistReorderItem.self)
                                                {
                                                    items, _ in
                                                    acceptDrop(items, before: id)
                                                } isTargeted: { targeted in
                                                    if targeted {
                                                        dropTargetID = id
                                                    } else if dropTargetID == id {
                                                        dropTargetID = nil
                                                    }
                                                }
                                                    .overlay(alignment: .top) {
                                                        Rectangle().fill(WupsyTheme.accent).frame(
                                                            height: 2
                                                        )
                                                        .opacity(dropTargetID == id ? 1 : 0)
                                                        .allowsHitTesting(false)
                                                    }
                                            }
                                        }
                                        Text(ProductText.playlistDropEnd.text)
                                            .wupsyFont(.caption).foregroundStyle(.secondary)
                                            .frame(maxWidth: .infinity, minHeight: 32)
                                            .contentShape(Rectangle())
                                            .overlay(alignment: .bottom) {
                                                Rectangle().fill(WupsyTheme.accent).frame(height: 2)
                                                    .opacity(dropAtEnd ? 1 : 0).allowsHitTesting(
                                                        false)
                                            }
                                            .dropDestination(for: PlaylistReorderItem.self) {
                                                items, _ in
                                                acceptDrop(items, before: nil)
                                            } isTargeted: {
                                                dropAtEnd = $0
                                            }
                                    }
                                }.wupsyPadding(.all, 8)
                                    .onAppear {
                                        // Opening the running playlist shows where it is.
                                        // Later changes never move the list.
                                        guard let shown = shownEntry else { return }
                                        selection = shown
                                        Task { scroll.scrollTo(shown, anchor: .center) }
                                    }
                            }
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    LibraryCollectionResponder(focus: entryFocus, remove: removeFocusedEntry)
                        .allowsHitTesting(false)
                )
                GroupBox(ProductText.playlistFromLibrary.text) {
                    Group {
                        if library.items.isEmpty {
                            ContentUnavailableView(
                                ProductText.libraryEmpty.text, systemImage: "photo.on.rectangle",
                                description: Text(ProductText.playlistImportHint.text))
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 6) {
                                    ForEach(LibraryOrder.visible(library.items)) { item in
                                        HStack(spacing: 10) {
                                            WallpaperPreview(item: item).frame(
                                                width: 44, height: 32
                                            )
                                            .clipShape(RoundedRectangle(cornerRadius: 5))
                                            Text(item.title).lineLimit(2)
                                            Spacer()
                                            Button {
                                                playlist.perform {
                                                    if definition.wallpaperIDs.contains(item.id) {
                                                        try playlist.remove(
                                                            item.id, from: playlistID)
                                                    } else {
                                                        try playlist.add(item.id, to: playlistID)
                                                    }
                                                }
                                            } label: {
                                                PlaylistEntryButtonLabel(
                                                    systemName: definition.wallpaperIDs
                                                        .contains(
                                                            item.id)
                                                        ? "checkmark" : "plus")
                                            }
                                            .accessibilityIdentifier(
                                                "playlist.membership.\(item.id)"
                                            )
                                            .accessibilityLabel(
                                                definition.wallpaperIDs.contains(item.id)
                                                    ? ProductText.playlistRemoveTitle.format(
                                                        item.title)
                                                    : ProductText.playlistAddTitle.format(
                                                        item.title)
                                            )
                                            .disabled(
                                                !playlist.canEditDefinition(playlistID)
                                            )
                                        }.buttonStyle(.borderless).wupsyPadding(.vertical, 5)
                                            .accessibilityElement(children: .contain)
                                    }
                                }
                            }.wupsyPadding(.all, 8)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(
                ProductText.playlistIntervalsHint.text
            )
            .wupsyFont(.caption).foregroundStyle(.secondary)
        }
        .wupsyPadding(.all, 26).background(WupsyTheme.background)
        .onChange(of: playlist.adoption) { _, adoption in
            if let adoption, adoption.playlistID == playlistID { selection = adoption.wallpaperID }
        }
        .onChange(of: definition.wallpaperIDs) { _, ids in
            if let selected = selection, !ids.contains(selected) { selection = nil }
        }
        .onChange(of: playlistID) { _, _ in
            selection = nil
            keyboardEntryID = nil
            dropTargetID = nil
            dropAtEnd = false
        }
    }

    @ViewBuilder private var playlistControls: some View {
        Picker(
            ProductText.playlistChangeEvery.text,
            selection: Binding(
                get: { definition.intervalSeconds },
                set: { seconds in
                    playlist.perform { try playlist.setInterval(seconds, for: playlistID) }
                }
            )
        ) {
            ForEach(PlaylistDefinition.intervals, id: \.seconds) { interval in
                Text(interval.title).tag(interval.seconds)
            }
        }.wupsyControlFrame(width: 280).disabled(!playlist.canEditDefinition(playlistID))
        Text(verbatim: definition.name).font(.callout).foregroundStyle(.secondary)
        Picker(
            ProductText.playlistPlaybackMode.text,
            selection: Binding(
                get: { definition.playbackMode },
                set: { mode in
                    playlist.perform {
                        try playlist.setPlaybackMode(playlistID: playlistID, mode: mode)
                    }
                }
            )
        ) {
            ForEach(PlaylistPlaybackMode.allCases, id: \.self) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .labelsHidden().wupsyControlFrame(width: 130)
        .disabled(!playlist.canSetPlaybackMode(playlistID))
    }

    private func acceptDrop(_ items: [PlaylistReorderItem], before target: UUID?) -> Bool {
        guard items.count == 1 else { return false }
        let accepted = playlist.acceptDrop(items[0], before: target, in: playlistID)
        dropTargetID = nil
        dropAtEnd = false
        return accepted
    }

    /// The entry of this playlist that is on the desktop.
    private var shownEntry: UUID? {
        guard playlist.activePlaylistID == playlistID,
            let current = playlist.state.playback?.currentWallpaperID, library.active?.id == current
        else { return nil }
        return current
    }

    private func selectEntry(_ id: UUID) {
        selection = id
        keyboardEntryID = entryFocus.focus() ? id : nil
    }

    private func removeFocusedEntry() {
        guard let id = keyboardEntryID, selection == id,
            playlist.selectedPlaylistID == playlistID,
            definition.wallpaperIDs.contains(id), playlist.canEditDefinition(playlistID)
        else { return }
        removeEntry(id)
    }

    private func removeEntry(_ id: UUID) {
        playlist.perform { try playlist.remove(id, from: playlistID) }
    }

    private func play(_ id: UUID) {
        selection = id
        playlist.play(id, in: playlistID)
    }

    private func playlistRow(_ item: Wallpaper, index: Int) -> some View {
        let selected = selection == item.id
        // The system's selection colors: accented in the active window, gray otherwise.
        let accented = selected && controlActiveState != .inactive
        let text = accented ? Color(nsColor: .alternateSelectedControlTextColor) : Color.primary
        let detail = accented ? text.opacity(0.85) : Color.secondary
        let fill =
            !selected
            ? Color.clear
            : Color(
                nsColor: accented
                    ? .selectedContentBackgroundColor : .unemphasizedSelectedContentBackgroundColor)
        return HStack(spacing: 9) {
            HStack(spacing: 9) {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(detail)
                    .wupsyControlFrame(width: 20, height: 32)
                    .contentShape(Rectangle())
                    .help(ProductText.playlistDrag.text)
                    .accessibilityLabel(ProductText.playlistDragTitle.format(item.title))
                Text("\(index + 1)").monospacedDigit().foregroundStyle(detail)
                    .wupsyControlFrame(width: 22)
                WallpaperPreview(item: item).frame(width: 44, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).lineLimit(2)
                    if playlist.pendingWallpaperID == item.id, !playlist.waitingToResume,
                        playlist.pendingActivationID == playlistID
                            || playlist.activePlaylistID == playlistID
                    {
                        Text(ProductText.preparing.text).wupsyFont(.caption).foregroundStyle(
                            detail)
                    } else if playlist.activePlaylistID == playlistID,
                        playlist.state.playback?.currentWallpaperID == item.id,
                        library.active?.id == item.id
                    {
                        Label(ProductText.playlistCurrent.text, systemImage: "play.fill").font(
                            .caption
                        )
                        .foregroundStyle(accented ? text : WupsyTheme.lavender)
                    }
                }
                Spacer(minLength: 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .wupsyPadding(.vertical, 6)
            .contentShape(Rectangle())
            .draggable(PlaylistReorderItem(sourcePlaylistID: playlistID, wallpaperID: item.id)) {
                Label(item.title, systemImage: "line.3.horizontal").wupsyPadding(.all, 8)
            }
            .disabled(!playlist.canEditDefinition(playlistID))
            // Outside the lock on editing: a locked entry can still be marked and played.
            .simultaneousGesture(TapGesture().onEnded { selectEntry(item.id) })
            .simultaneousGesture(TapGesture(count: 2).onEnded { play(item.id) })
            .help(ProductText.playlistEntryHelp.text)
            Button {
                removeEntry(item.id)
            } label: {
                PlaylistEntryButtonLabel(systemName: "xmark.circle")
            }
            .accessibilityIdentifier("playlist.remove.\(item.id)")
            .help(ProductText.playlistRemove.text)
            .accessibilityLabel(ProductText.playlistRemoveTitle.format(item.title))
            .foregroundStyle(detail)
            .disabled(!playlist.canEditDefinition(playlistID))
        }.buttonStyle(.borderless)
            .foregroundStyle(text)
            .wupsyPadding(.horizontal, 6)
            .background(fill, in: RoundedRectangle(cornerRadius: 6))
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .contextMenu {
                Button(ProductText.moveUp.text) {
                    playlist.perform { try playlist.move(item.id, by: -1, in: playlistID) }
                }
                .disabled(!playlist.canEditDefinition(playlistID) || index == 0)
                Button(ProductText.moveDown.text) {
                    playlist.perform { try playlist.move(item.id, by: 1, in: playlistID) }
                }
                .disabled(
                    !playlist.canEditDefinition(playlistID)
                        || index == definition.wallpaperIDs.count - 1)
            }
            .accessibilityActions {
                Button(ProductText.playFromHere.text) { play(item.id) }
                if playlist.canEditDefinition(playlistID), index > 0 {
                    Button(ProductText.moveUp.text) {
                        playlist.perform { try playlist.move(item.id, by: -1, in: playlistID) }
                    }
                }
                if playlist.canEditDefinition(playlistID), index < definition.wallpaperIDs.count - 1
                {
                    Button(ProductText.moveDown.text) {
                        playlist.perform { try playlist.move(item.id, by: 1, in: playlistID) }
                    }
                }
            }
    }
}

// Keep the standard borderless Button's keyboard/AX behavior. Reserve the hit
// area in layout (not an overlay); trailing alignment preserves the icon position.
struct PlaylistEntryButtonLabel: View {
    let systemName: String
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        Image(systemName: systemName)
            .frame(width: 36, height: 36, alignment: .trailing)
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.primary.opacity(isEnabled && hovering ? 0.07 : 0))
                    .allowsHitTesting(false)
            }
            .onHover { hovering = $0 }
    }
}

extension UTType {
    fileprivate static let wupsyPlaylistEntry = UTType(
        exportedAs: "com.wirdschonsoftware.wupsy.playlist-entry")
}

/// Carries existing Library identity only, never a title, position or media copy.
struct PlaylistReorderItem: Codable, Transferable {
    let sourcePlaylistID: UUID
    let wallpaperID: UUID
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .wupsyPlaylistEntry)
    }
}
