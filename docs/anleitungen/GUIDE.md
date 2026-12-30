# Wupsy user guide

[Deutsch](ANLEITUNG.md)

This guide explains how to install Wupsy, play and organize wallpapers, use playlists, adjust quality and displays, and what to do when something does not behave as expected. The built-in wallpaper editor has its own [editor guide](EDITOR.md); every effect has a guide of its own (see [Guides for every topic](#guides-for-every-topic)).

Contents: [Guides for every topic](#guides-for-every-topic) · [Install and update](#install-and-update) · [The basics](#the-basics) · [Library and supported media](#library-and-supported-media) · [Playback and switching](#playback-and-switching) · [Quality, resolution and frame rate](#quality-resolution-and-frame-rate) · [Playlists](#playlists) · [Displays and interruptions](#displays-and-interruptions) · [Performance diagnostics](#performance-diagnostics) · [Backup and restore](#backup-and-restore) · [Frequently asked questions](#frequently-asked-questions) · [If you know an earlier version](#if-you-know-an-earlier-version) · [Acknowledgements](#acknowledgements)

## Guides for every topic

All user guides are in this folder, in English and in German.

| Topic | English | Deutsch |
| --- | --- | --- |
| Install, library, playback, playlists, displays, backup (this guide) | [User guide](GUIDE.md) | [Benutzeranleitung](ANLEITUNG.md) |
| Keyboard shortcuts of the app, library, editor and manual | [Keyboard shortcuts](SHORTCUTS.md) | [Tastaturkurzbefehle](TASTENKUERZEL.md) |
| The wallpaper editor: layers, [image rotation](EDITOR.md#image-rotation-rotate-image-layers), saving, limits, saving problems | [Editor](EDITOR.md) | [Editor](EDITOR.de.md) |
| Flow | [Flow](FLOW.md) | [Strömung](STROEMUNG.md) |
| Ripple | [Ripple](RIPPLE.md) | [Wellen](WELLEN.md) |
| Clouds | [Clouds](CLOUDS.md) | [Wolken](WOLKEN.md) |
| Fog | [Fog](FOG.md) | [Nebel](NEBEL.md) |
| Rain | [Rain](RAIN.md) | [Regen](REGEN.md) |
| Storm | [Storm](STORM.md) | [Gewitter](GEWITTER.md) |
| Starfield | [Starfield](STARFIELD.md) | [Sternenfeld](STERNENFELD.md) |
| Music Notes | [Music Notes](MUSIC-NOTES.md) | [Musiknoten](MUSIKNOTEN.md) |
| Text | [Text](TEXT.md) | [Schrift](SCHRIFT.md) |
| Particles | [Particles](PARTICLES.md) | [Partikel](PARTIKEL.md) |
| Cursor Trail | [Cursor Trail](CURSOR-TRAIL.md) | [Maustrail](MAUSTRAIL.md) |
| Slime and Slime Puddle | [Slime](SLIME.md) | [Schleim](SCHLEIM.md) |
| Bubbles | [Bubbles](BUBBLES.md) | [Blasen](BLASEN.md) |

The technical documents for developers are separate and are not needed to use Wupsy: [effect contracts](../effects/WSS-EFFECTS.md) and the other documents in the repository.

## Install and update

**Requirements.** Wupsy runs on Macs with **Apple silicon** and targets **macOS 14 or later**. It has been tested on one physical Mac, with an M4 Max chip and macOS 27, and in virtual machines with macOS 26 and macOS 15. On macOS 15, selected workflows were tested with development builds, including update installation and automatic drafts. Update installation has so far been tested only between development builds. Virtual machines do not confirm performance or output on physical displays. macOS 14 remains untested in practice. Intel Macs are not supported.

**Performance.** How smoothly a wallpaper plays depends on the resolution, the refresh rate, the number of layers and the complexity of the effects. Not every scene runs at the highest quality and full frame rate on every supported Mac. Performance has not been compared across Mac models, so there is no recommendation for particular devices. If a scene does not run smoothly, choose a lower [quality profile, resolution or frame rate](#quality-resolution-and-frame-rate) or simplify the scene.

**Install.**

1. Download the `.dmg` from the **Assets** of the latest release on the Wupsy GitHub page. If you like, check it against the `.dmg.sha256` file next to it.
2. Open the disk image and copy `Wupsy.app` to **Applications**. Wait for the copy to finish, then eject the disk image.
3. Open Wupsy from **Applications**.

The download carries an ad-hoc signature, not an Apple Developer ID signature, and is not notarized. macOS may therefore block the first start. In that case open **System Settings → Privacy & Security** and approve Wupsy there. Do not switch off macOS security features for this.

**First start.** Wupsy has no Dock icon and is not listed in the Command-Tab switcher. You find it as an icon in the menu bar. On start, it opens its main window with the Overview page. Closing that window leaves Wupsy and the wallpaper running; choose **Quit Wupsy** in the menu bar menu to end it. After quitting, your macOS wallpaper is visible again.

**Update from version 0.11.0 or earlier.** These versions cannot install updates themselves. Install the new version once by hand: quit Wupsy, copy the new `Wupsy.app` to **Applications** and replace the old one. Do not run an older version at the same time as the new one. From version 0.11.1, Wupsy can install later updates itself.

**Update within Wupsy.** Choose **Check for updates now** in the menu bar menu, or turn on **Automatically check for updates** in **Settings → General**. Wupsy then looks for a new version about once a day while it is running. Nothing is downloaded or installed without your consent.

1. When there is a new version, a window shows its number and the release notes.
2. Choose **Back Up and Install Update** (recommended) or **Install Update**. **Cancel** changes nothing. The backup is a normal [library backup](#backup-and-restore), and you keep the file. If the backup fails or you cancel it, Wupsy does not install the update.
3. If an open editor has unsaved changes, Wupsy asks what to do with them first.
4. Wupsy downloads the update, checks its signature, quits and reopens. A message then confirms the new version. It can be behind the window you are working in.

After you cancel an offered version, Wupsy offers it automatically again after seven days at the earliest. You can check for it yourself at any time.

**Cancel or interrupt an update.** You can cancel during the download and preparation, and Wupsy then withdraws the update. If Wupsy cannot confirm this, it tells you: the update might still be installed when you quit. If Wupsy ends unexpectedly shortly before the installation, the update can be installed as well. If an update was not completed, check for updates again or install the new version by hand.

**Location of the app.** Wupsy can update itself only in a folder that you are allowed to change, not on the disk image. An update normally needs no administrator password. If the permissions change during the update, macOS may still ask for one, and Wupsy does not respond until you answer. Cancel that prompt and do not enter a password. Download the new version from the official download page instead and replace Wupsy yourself. After you cancel, Wupsy shows a button for that page.

If Wupsy is on an external drive, macOS may ask for access to removable volumes during an update. Answer the question so the update can continue. Updating is easiest when Wupsy is in the Applications folder on the internal drive.

Your wallpapers, playlists, favorites and settings are stored outside the app, in `~/Library/Application Support/Wupsy`, `~/Library/Caches/Wupsy` and the preferences of Wupsy. An update replaces only the app and leaves this data in place. Before an update, a [backup](#backup-and-restore) is still a good idea.

**Launch at login.** Switch on **Settings → General → Launch at Login**. If macOS asks for approval, use **Approve in Login Items…**. On start, Wupsy restores the wallpaper or playlist that was active when you quit. A pause you set yourself is kept as well.

## The basics

### The menu bar menu

The Wupsy icon in the menu bar shows what Wupsy is doing at the top and offers:

- **Open Wupsy** opens the main window.
- **Pause Wallpapers** / **Resume Wallpapers** pauses or continues playback.
- **Edit Desktop Widgets** arranges the [desktop widgets](../formats/WIDGETS.md); the item changes to **Done Editing Widgets**.
- **Open Editors** appears while editors are open and brings a covered or minimized editor to the front.
- **Unsaved Drafts…** shows changes that Wupsy [kept automatically](EDITOR.md#automatic-drafts) while you edited. A number gives the open drafts.
- **Settings…**, a manual update check, **About Wupsy** and **Quit Wupsy**.

### The main window

The sidebar leads to **Overview**, **All wallpapers**, **Favorites**, your **Playlists** and **Widgets**. Selecting a wallpaper shows its preview. A single click on a card previews it, a double click applies it. The shortcut ⌘↵ applies the selected wallpaper, ⌘O imports, ⌘N creates a new wallpaper. Shortcuts work while a Wupsy window is active; Wupsy has no menu bar of its own. All shortcuts are listed in [Keyboard shortcuts](SHORTCUTS.md).

Further down, the sidebar holds the [quality settings](#quality-resolution-and-frame-rate), the current wallpaper with a **Stop** button, the **Format guide** and a three-dot menu with **Performance Diagnostics**, **Clear optimized copies** and **Settings…**.

### Apply, pause, stop

1. Select a wallpaper and double-click it, press ⌘↵ or use **Set wallpaper**. It plays on the desktop.
2. **Pause Wallpapers** (menu bar menu, or ⇧⌘P in an active Wupsy window) holds playback; **Resume Wallpapers** continues it.
3. **Stop** (in the main window) removes Wupsy's wallpaper from the desktop. Your macOS wallpaper shows again, and a running playlist ends.

**Pause and Stop differ.** A pause keeps the wallpaper and your place; Stop removes it. Applying a wallpaper again, or activating a playlist, ends a pause you set yourself.

What a pause holds depends on the type:

| Type | During a pause | On resume |
| --- | --- | --- |
| Native scene, image, video, animated GIF | The last picture stays on the desktop. | Animation, video or GIF continue from the held position. |
| Web wallpaper | The page is unloaded. | The page is loaded again and starts over; changes the page had made are lost. |

When you restart while paused, Wupsy shows the image, frozen scene or first frame of a GIF or video after preparation. A playlist timer stays paused too. A paused HTML page remains unloaded until **Resume** loads it again.

The previews in the library and in the editor run independently of the desktop and are not stopped by pause.

### Settings

Choose **Settings…** in the menu bar menu or in the three-dot menu of the main window.

| Tab | Contents |
| --- | --- |
| **General** | **Launch at Login**, **Automatically check for updates** |
| **Appearance** | **Interface Size** 100%, 125% or 150% for Wupsy windows; canvas zoom and wallpaper resolution are independent of it |
| **Library** | **Back Up Library…**, **Restore Library…** |
| **Playback** | **All Displays**, **Pause on Battery**, **Power saving** (see [Displays and interruptions](#displays-and-interruptions)) |

## Library and supported media

### Add wallpapers

Choose **Add wallpaper** or **Import Wallpaper…** (⌘O), or drop files or project folders into the main window. **New Wallpaper…** (⌘N) opens the editor with a new native scene. Imports copy the content into the library; your originals stay where they are. Importing the same file again creates a separate copy. If only part of a batch succeeds, the result lists what was imported and what failed.

| Type | What you import | Notes |
| --- | --- | --- |
| Image | PNG, JPEG, HEIC, TIFF | Static wallpaper. |
| Animated GIF | GIF | Plays on the desktop; the library preview shows the first frame. |
| Video | MP4, MOV, M4V | Loops. It needs a codec that macOS can play, such as H.264 or HEVC. |
| Web | A single HTML file, or a project folder with `index.html` at its top level | See below. |
| Native scene | A project folder with `scene.wss.json`, or that file itself | Opens in the [editor](EDITOR.md). Wallpaper Engine projects, PKG/TEX files and external shaders are not supported. |

**Web wallpapers.** A selected HTML file is imported **alone**; nothing else from its folder is copied. If the page uses other local files, such as stylesheets, scripts or images, import its whole project folder, with `index.html` at the top level. The folder is copied completely, so choose only a folder that belongs to the wallpaper. If a folder contains a web project without a top-level `index.html`, Wupsy says so; rename the start page to `index.html` and import again. Web wallpapers run scripts and may use the network. Import only content you trust. Quality settings cannot restrict arbitrary web pages. Web wallpapers show a still preview in the library that is created in the background.

**Native scenes.** If you select a scene folder together with the files its `scene.wss.json` refers to, Wupsy imports the scene once. Files in the folder that the scene does not refer to are not copied. A scene saved by a newer Wupsy version can be refused by an older one; the message then names the version.

### Limits and invalid files

Wupsy checks files when you import and apply them, and explains what is wrong:

| What | Limit |
| --- | --- |
| Images | up to 150,000,000 pixels in total and 32,768 pixels per side; no file size limit |
| Animated GIFs | a canvas of up to 16,777,216 pixels (4096 × 4096) and 8192 pixels per side; up to 20,000 frames |
| Web project folders | up to 50,000 files and folders, nested at most 29 levels, without colons, backslashes or Finder aliases in names |

For a web folder of 2,000 or more files, or 1 GiB or more, Wupsy asks for confirmation first. It also needs enough free disk space on the library volume, including a reserve. Files that are cut off or damaged are refused on import. For large animations, the message suggests converting the GIF to MP4. Files that were stored before a limit existed stay in the library; their preview then shows a warning, and applying them reports the reason before the running wallpaper is touched.

If an import fails, the message offers **Details** with technical information you can copy. Only a higher scene version or an unknown feature suggests that a newer Wupsy may help.

### Organize

- **Search** and the filters **All**, **Video**, **Images**, **GIF**, **Web** and **Scenes** narrow the list.
- The heart marks a **Favorite**; **Favorites** shows only those.
- Press Return on a selected wallpaper, or choose **Rename…**, to rename it.
- Drag cards to change the order. With the grid focused, the arrow keys move the selection and the preview follows.
- The context menu of a card also offers **Edit Wallpaper…** (for scenes and for PNG, JPEG, HEIC and TIFF images; how the editor stores an image is explained in [Adding and replacing images](EDITOR.md#adding-and-replacing-images)), **Apply wallpaper**, **Add to Playlist**, **Show in Finder** and **Remove Wallpaper from Library**. Removing deletes Wupsy's copy; your original files stay.
- **Clear optimized copies** in the three-dot menu deletes unused optimized video copies. Files that are playing are kept.

## Playback and switching

When you change the wallpaper by hand, by activating a playlist or by rotation, the **current wallpaper stays visible until the new one is ready**. That also holds while a video is prepared for the first time and when a preparation fails; in that case the old wallpaper stays and Wupsy reports the problem. A change is not retried automatically.

- Preparing some media takes time, for example a video that needs an optimized copy, or a large GIF or web page. If a video, GIF or web wallpaper is not ready within 20 seconds, the change fails and the old wallpaper stays.
- Choosing something else while a change is pending replaces the pending choice.
- A pause, sleep or a missing display does not discard your choice. Wupsy prepares it again afterwards.
- Applying a wallpaper by hand ends a running playlist rotation but keeps the playlist. **Stop** ends playback and also removes the wallpaper.
- There is no guarantee that a switch is free of delays or always succeeds; very large or complex media can take noticeably longer.

**Animated GIFs.** Large or long GIFs need much memory, take longer to prepare and can run slower than their original speed. How much depends on the canvas, the number of frames and the quality profile; Original needs the most. For very large animations, a suitable video format is often the better choice. There is no general file size limit, but the canvas and frame limits above apply.

**Video problems.** If a video stalls, Wupsy tries to recover on its own. If that repeatedly fails, the wallpaper stays and the message asks you to choose **Resume** or another file.

## Quality, resolution and frame rate

**Quality Profile** in the main window controls how much effort Wupsy spends:

| Profile | Scenes | Videos | Images and GIFs |
| --- | --- | --- | --- |
| **Original** (default) | higher render limits | play unchanged, without re-encoding | decoded within screen and profile limits |
| **Balanced** | edge of up to 2560 pixels, up to 30 FPS | an HEVC copy is made only if the source is larger or faster than that | decoded within the limits |
| **Eco** | edge of up to 1280 pixels, up to 24 FPS | an HEVC copy is made only if the source is larger or faster than that | decoded within the limits |

For scenes, **Resolution** (**Standard** or **HiDPI**) and **FPS** (24, 30 or 60) appear while a scene is selected or running. The profile may lower them. The frame rate actually reached depends on your display's refresh rate: it is the refresh rate divided by a whole number. On a 60 Hz display, 24 FPS therefore gives about 20 FPS; on a 120 Hz display it gives exactly 24 FPS. Video frame rates are not changed by the FPS setting, and the frame rate of a web wallpaper depends on its project. Optimized video copies are kept in a cache of limited size; your originals are never changed.

The first optimized copy of a video can use extra processor and graphics power while it is made. Lower profiles reduce the load, but Wupsy promises no fixed values for speed or memory: what you see depends on the media, your Mac and the screen.

**Changing settings while a wallpaper plays.** Quality, resolution and frame rate change without restarting scenes, images, GIFs and videos: the current wallpaper stays visible. For a video, the current file keeps playing until the new copy is ready, and there can be a brief moment when the picture stands still. During a pause, the change is applied on resume. Web wallpapers are reloaded.

## Playlists

A playlist plays several wallpapers one after another, in order or shuffled.

### Create and edit

1. In the sidebar, choose **New Playlist…** and enter a name.
2. Open the playlist. On the right, **Add from library** lists your wallpapers; add the ones you want. **Remove from Playlist** takes one out again.
3. Drag entries to change the order, or use **Move up** and **Move down** in an entry's context menu.
4. Set **Change every** to 1, 5, 15, 30 minutes, 1, 2, 6 or 24 hours. The 5 and 10 second intervals are for tests; very short intervals leave little time for preparing the next wallpaper.
5. Set the **Playback mode** to **In order** or **Shuffle**. Shuffle plays every entry once per round and avoids an immediate repeat.

Wallpapers can be in several playlists. Rename or delete a playlist from its context menu in the sidebar. Deleting a playlist does not delete any wallpaper.

### Start and stop

Switch **Enable rotation** on, or double-click the playlist in the sidebar. A playlist needs at least two different wallpapers that are available in the library. Only one playlist rotates at a time; switching another one on replaces it. Switching it off keeps the wallpaper that is shown. A playlist that was active when you quit starts again with the next launch, with a full interval.

If the first wallpaper of a playlist is still being prepared, the switch can also be used to cancel the activation. The previous playlist then keeps playing.

### Choose an entry

- A **single click** on an entry only marks it. Nothing is played.
- A **double click** plays the playlist from that entry (VoiceOver: **Play from here**). It works in an active playlist as a jump, and in an inactive one it starts the playlist at that entry. Double-clicking the entry that is already shown only restarts its interval.
- The mark and the label **Current** are different: **Current** always names the entry on the desktop. While the playlist runs, the mark follows the shown entry. The list scrolls to it only when you open the page.
- Wallpapers in the library keep applying on their own: applying one there ends the rotation.

The **full interval begins when an entry is actually shown**, not when it is chosen. If an entry cannot be played, the shown wallpaper stays, the playlist keeps its remaining time, and a message appears.

### Pauses and interruptions

Pausing, sleep and a missing display freeze the rotation and its remaining time. Wupsy continues afterwards without catching up. A temporary interruption never ends a playlist, and neither does a change of quality or frame rate. A change that was due is prepared again once the interruption is over. Only a real playback error, applying something else, **Stop** or quitting ends a rotation.

Videos need preparation. A playlist prepares the next video in advance, but with very short intervals the first round can still take longer, and a change may then arrive later than the set time.

While a rotation change is pending, its playlist cannot be deleted and its mode cannot be changed; name, entries, order and interval stay editable. While an activation is pending, entries, order, interval, mode and deletion are locked for the playlists involved. Switching the playlist off lifts the locks.

## Displays and interruptions

**All Displays** (**Settings → Playback**, on by default) plays the same wallpaper on every connected display. Switched off, only the main display is used. The change applies immediately. Wupsy does not assign different wallpapers to different displays.

Wupsy pauses by itself, and shows the reason in its status, when:

| Reason | Status text | When it applies |
| --- | --- | --- |
| You paused | Paused by you | until you resume |
| Display sleep | Display asleep | until the display wakes |
| Session inactive | Session inactive | for example with another user logged in |
| Battery | On battery | if **Pause on Battery** is on (default) |
| Power saving | Low Power Mode, Cooling down | if **Power saving** is on (default), in Low Power Mode and under high temperature |
| Memory | Paused · critical memory pressure | when macOS runs critically low on memory |

When all reasons are gone, playback continues by itself. Only a pause you set yourself waits for you. On a laptop, **Pause on Battery** is the most common reason why nothing moves; switch it off in **Settings → Playback** to keep playing on battery.

**Sleep and wake.** After wake, Wupsy waits for the displays to settle and then resumes. A display that briefly disappears during wake does not end playback. If a display is removed and comes back, Wupsy reconnects it; with no display at all, the wallpaper waits until one returns. Web wallpapers are rebuilt when the display configuration really changes. If a change happens during that time, it is prepared again afterwards.

These cases were tested with simulated displays and with an HDMI setup. Other setups with several physical displays have not been verified, and Wupsy does not promise to work with every display configuration. Wupsy does not yet pause by itself when another app runs full screen; use **Pause Wallpapers** for that.

## Performance diagnostics

Choose **Performance Diagnostics** in the three-dot menu of the main window to open a small panel that floats above other windows and starts closed on every launch. If several displays play, pick the display. It measures while it is open and stops when you close it. It shows a compact view and, under **More information**, an extended one. Frame measurements exist only for native scenes; for other wallpapers the panel shows just the playback status.

| Value | Meaning |
| --- | --- |
| **Renderer status** | Running, Paused, On demand or Render error |
| **Target FPS** | the frame rate requested from the graphics system |
| **Presented FPS** | presentations that Metal confirmed per second; a dash means there is no rate |
| **GPU completions/s** | finished graphics work packages per second |
| **CPU encoding time**, **GPU render time** | mean times per frame |
| **Process CPU usage** | processor time of Wupsy; one fully used processor core is 100%, so values above 100% are possible |
| **Process memory**, **Metal memory** | memory attributed to Wupsy and graphics memory; they can overlap, so do not add them |

Target, presented and completed frames differ on purpose: the target is the request, presentations are what Metal confirmed, and completions are finished graphics work. On a covered desktop, macOS may report few or no presentations although the scene keeps running. A single figure does not tell you whether memory use is normal. The editor has its own diagnostics in Live Preview (the gauge), which run independently.

## Backup and restore

In **Settings → Library**:

- **Back Up Library…** writes a `.wssbackup` file. It contains your wallpapers, playlists, favorites, the saved playback settings and your widget setup. Only **saved** changes are included, not the [automatic drafts](EDITOR.md#automatic-drafts) of the editor or Undo history. Interface size, login item and display positions are not included, nor are the optimized video copies.
- **Restore Library…** replaces the current library with the backup after you confirm. Playback stops during the restore, open editors are dealt with first (unsaved changes are asked about), and Wupsy must be restarted afterwards. Restored wallpapers and playlists start inactive.

A backup is **not encrypted** and may contain private images, web sources and metadata, so store it privately. Backup fails if wallpaper source data is missing from the library. An optimized copy cannot replace it. The fonts of [text layers](TEXT.md#when-a-font-is-missing) are not in the backup, only their names. Restore backups containing new scene features such as text layers, particles, image rotation or linked paths in a version that supports those features. While a backup or restore runs, other library changes wait.

Back up your library **before updating**. When Wupsy installs an update itself, it offers to do this for you. Keep this backup in case you want to return to your previous version of Wupsy. Older versions may be unable to restore backups made with newer versions.

## Frequently asked questions

**A new wallpaper is not shown right away.** The old one stays until the new one is ready. Videos, large GIFs and web pages need time; after 20 seconds the change fails and you get a message. See [Playback and switching](#playback-and-switching).

**Nothing moves.** Look at the status in the menu bar menu. Pause, battery, Low Power Mode, heat or display sleep stop playback, see [Displays and interruptions](#displays-and-interruptions).

**What is the difference between Pause and Stop?** Pause keeps the wallpaper and your place and resumes; Stop removes the wallpaper and ends playlist rotation.

**A web wallpaper starts over after a pause.** Web pages are unloaded during a pause to free resources and loaded again on resume.

**A file cannot be imported.** Read the message: it names the limit or the missing file. Check the format, the [limits](#limits-and-invalid-files), whether a web folder has a top-level `index.html`, and whether the file is complete.

**A large GIF needs a lot of memory.** That comes with large or long animations, especially in the Original profile. Choose Balanced or Eco, shrink the animation, or convert it to MP4.

**An effect cannot be added in the editor.** A caption below the layer list names the cause, such as the limit of 32 effects per image or 256 effect passes per wallpaper, or a missing image layer. See [Resource limits in the editor guide](EDITOR.md#resource-limits).

**Wupsy ended unexpectedly while I was editing.** After the next start, Wupsy shows the drafts it kept automatically. Restore a draft and save it. The changes of the last seconds may be missing. See [Automatic drafts](EDITOR.md#automatic-drafts).

**Are automatic drafts a backup?** No. They only keep unsaved changes in the editor. [Back Up Library…](#backup-and-restore) protects your whole library.

**A scene cannot be saved.** The message tells you what happened and whether your last saved version is intact. See [Saving problems and temporary files](EDITOR.md#saving-problems-and-temporary-files).

**The playlist does not switch on.** It needs at least two different, available wallpapers. While another change is pending, some actions are locked until it finishes or you switch the playlist off.

**Wupsy cannot be updated in its location.** Wupsy is on a disk image, or you are not allowed to change its folder. Quit Wupsy, move it to **Applications** and open it from there, see [Install and update](#install-and-update).

**Checking for updates does not work.** After a check that you started yourself, the message names the cause if Wupsy knows it for certain. Nothing was downloaded or changed. You can check again or open the download page from the message. Automatic checks stay silent when they fail.

| Message | What you can do |
|---|---|
| macOS reports that there is no internet connection. | Check your connection, then check again. |
| The update server could not be reached. | Open another web page. If that works, try again later. |
| The update server did not respond in time. | Try again later. |
| The server currently has no update information. | There may still be a new version. Try again later or look at the download page. |
| The update server reports a problem. | Try again later; you cannot do anything about it. |
| The update information could not be read. | Try again later. |
| The exact cause is not known. | Try again later. If it stays that way, use the download page. |
| Wupsy could not confirm that the update comes unmodified from the developer. | Only download Wupsy from the official download page. |

**macOS blocks Wupsy at the first start.** Approve it in **System Settings → Privacy & Security**, see [Install and update](#install-and-update).

**Where is my data?** In `~/Library/Application Support/Wupsy` (wallpapers, playlists) and `~/Library/Caches/Wupsy` (optimized videos and thumbnails). Use a [backup](#backup-and-restore) rather than copying these folders.

## If you know an earlier version

For users of Wupsy 0.9.0 and earlier, these behaviors are different or new:

- A new wallpaper replaces the old one only when it is ready, also for videos and between playlist entries.
- Quality, frame rate and resolution can change while a wallpaper plays, without it disappearing.
- In playlists, a double click plays from an entry; a single click only marks it.
- Imports and applying check images, GIFs and web folders against limits and explain refusals.
- The editor explains reached limits in plain words, names missing temporary files, and can copy and paste colors and HEX values. See the [editor guide](EDITOR.md).

If you used Wupsy 0.11.0 or earlier, these functions are also new:

- Wupsy can install updates itself. See [Install and update](#install-and-update).
- The editor keeps unsaved changes as [automatic drafts](EDITOR.md#automatic-drafts).
- After saving, Wupsy removes unused files from the wallpaper's project if it can [safely tell that they are no longer needed](EDITOR.md#save-save-as-and-close). Other files stay.

If you used Wupsy 0.11.1 or earlier, these functions are added:

- [Text layers](TEXT.md) put your own text on the wallpaper, fixed, moving or along a path.
- Music Notes can have a [gradient](MUSIC-NOTES.md#color-notes-with-a-gradient) and look [raised, with light and material](MUSIC-NOTES.md#raised-notes-with-light-and-material).
- Every effect can be reset to its defaults, [setting by setting](EDITOR.md#reset-single-settings) or [as a whole](EDITOR.md#reset-a-whole-effect).
- If an update check you started fails, Wupsy names the [cause](#frequently-asked-questions) when it knows it for certain.

Wallpapers and backups with text layers or the new Music Notes settings [cannot be opened](MUSIC-NOTES.md#older-wupsy-versions) in Wupsy 0.11.1 and earlier.

## Acknowledgements

Wupsy uses the open-source [Sparkle](https://sparkle-project.org/) framework for automatic update installation. Many thanks to the developers and contributors of the Sparkle project.
