[English](README.md) | [Deutsch](README.de.md)

<p align="center"><img src="Brand/Wupsy-Logo-v2.png" width="112" alt="Wupsy icon"></p>
<h1 align="center">Wupsy</h1>

Wupsy is a native macOS app for animated desktop wallpapers, custom scenes and desktop widgets. Play videos, GIFs or local web projects, turn your own images into animated wallpapers in the built-in editor, and organize them in a library with favorites and playlists. It lives in the menu bar and needs no Dock icon.

## Download and install

Wupsy requires **Apple silicon (ARM64)**. The minimum system version is **macOS 14.0**. Testing takes place on one physical Mac, with an M4 Max chip and macOS 27, and in virtual machines with macOS 26 and macOS 15. The published 0.12.0 app was checked by hand on macOS 26 and macOS 15 before its release. The automatic update from the published 0.11.1 to 0.12.0 was carried out on the physical Mac with macOS 27. On macOS 15 and 26, automatic update installation was tested only between development builds. Virtual graphics cannot confirm presentation on physical displays or performance. macOS 14 remains untested in practice. The current download uses an ad-hoc signature and has no Apple Developer ID signature or notarization.

How smoothly a wallpaper plays depends on the resolution, the refresh rate, the number of layers and the complexity of the effects. Not every scene runs at the highest quality and full frame rate on every supported Mac. Performance has not been compared across Mac models, so there is no recommendation for particular devices. The library offers [quality, resolution and frame rate settings](docs/anleitungen/GUIDE.md#quality-resolution-and-frame-rate).

1. Download the `.dmg` and its matching `.dmg.sha256` file from the **Assets** section. [Latest GitHub release](https://github.com/Minischatten/Wupsy/releases/latest)
2. In Terminal, go to the folder containing both files and run the command below. Replace `<version>` with the version in the downloaded filename. Continue when the checksum reports `OK`.

   ```sh
   shasum -a 256 -c "Wupsy-<version>.dmg.sha256"
   ```

3. Open the disk image, copy `Wupsy.app` to **Applications**, wait for the copy to finish, then eject the disk image and open the copied app. If macOS blocks the app, you can approve it under **System Settings → Privacy & Security**.

You can also [build from source](#build).

### Updates

From version 0.11.1, Wupsy can install updates itself. **Version 0.11.0 and earlier cannot do this, so install the new version once by hand:** quit Wupsy and replace the app in **Applications** as described above. Your library and settings are stored outside the app and stay in place.

Choose **Check for updates now** in the menu bar menu, or turn on **Automatically check for updates** under **Settings → General**. Wupsy shows the release notes and downloads the update only after you agree. You can [back up your library](#data-and-backups) in the same step, install without a backup or cancel. Wupsy then checks the signature of the update, quits and reopens.

If Wupsy is on an external drive, macOS may ask for access to removable volumes during an update. Answer the question so the update can continue. Updating is easiest when Wupsy is in the Applications folder on the internal drive. [More about updates](docs/anleitungen/GUIDE.md#install-and-update)

## User guides

The **built-in manual** has 16 chapters in English and German. Choose **Manual …** from the menu bar icon or press **⌘?** in any Wupsy window (**⌘⇧ß** on a German keyboard). Search across chapters, jump to a section using the outline or switch languages. The manual follows the interface size and works independently of the editor and playback. [Keyboard shortcuts](docs/anleitungen/SHORTCUTS.md) · [Tastaturkurzbefehle](docs/anleitungen/TASTENKUERZEL.md)

The guides cover installation, the library, playback, playlists, displays, backups and all 14 effects. Start with the [overview of all guides](docs/anleitungen/GUIDE.md#guides-for-every-topic) or go straight to the [editor guide](docs/anleitungen/EDITOR.md). German guides start at [Anleitungen](docs/anleitungen/ANLEITUNG.md#anleitungen-zu-jedem-thema).

## Open Editors: every editor in the menu bar

Choose **Open Editors** from the Wupsy icon in the menu bar to jump straight to any open editor. The menu lists covered and minimized editors as well as wallpapers that were never saved, numbers equal names, brings your choice to the front and restores it if minimized.

Wupsy runs without a Dock icon, also while you edit. It does not appear in the Command-Tab application switcher, and the menu bar keeps showing the previously used app. **Command-W** closes only the active Wupsy window, like its red close button. An editor with unsaved changes asks first, and desktop playback keeps running.

## Library and desktop playback

- **Import and organize.** Use **Add wallpaper** or drop files into the library. Search and filter your collection, mark favorites, rename a selected wallpaper with Return, and drag cards to change their saved order. With the grid focused, the arrow keys move the selection and update the preview. The grid scrolls to keep the selection visible. Imports copy content into the managed library. Wupsy checks images and GIFs against size limits when you import them and again when they are shown or applied, and web project folders when you import them. It explains in plain words why a file is refused. Web wallpapers get a preview picture in the library. A WSS project selected together with files it references is imported once, and a partial import lists what succeeded and what failed. Reimporting creates a separate copy. Removing a managed entry deletes its local copy.
- **Playlists.** Create named playlists with their own interval and sequential or shuffle playback. Activation requires at least two distinct available wallpapers. Pause holds the remaining interval. Explicitly activating a playlist clears manual pause. System pause conditions still apply. Applying a wallpaper manually or choosing Stop ends rotation and keeps the playlist definition. A playlist prepares its next video in advance; with very short intervals the first round can still take longer. Double-click an entry to play the playlist from that wallpaper; a single click only marks it, and during playback the mark follows the shown wallpaper. Switching a playlist off keeps the wallpaper that is shown. With **⌫** or **⌦**, remove the focused entry from a playlist or confirm deletion of the focused playlist in the sidebar. Deleting a playlist keeps its wallpapers in the library.
- **Playback.** Apply a wallpaper from the library and use Pause or Resume from the menu bar. Pause keeps the visible desktop frame for native WSS scenes, static images, videos and animated GIFs. Animations and videos resume from the frozen position. Local web wallpapers unload during pause and reload on resume. Library and editor previews run independently. On launch, Wupsy restores the active wallpaper or playlist and any manual pause. Paused images and scenes are visible, videos and GIFs show their first frame, and HTML stays unloaded until you resume. **Stop** removes the wallpaper from the desktop and keeps it in the library. Closing the library window leaves playback running. Quit Wupsy from the menu bar to end it. When you change the wallpaper, the current one stays until the new one is ready, also during the first preparation of a video copy, and it stays if preparation fails. A pause or sleep does not discard your choice; it is applied afterwards. Interruptions such as sleep or a display change do not end a playlist. Animated GIFs are decoded in the background. Changing the video quality, WSS resolution or frame rate keeps the running wallpaper going. Video playback can make limited recovery attempts after a playback problem.
- **Displays and settings.** Play on the main display or enable **All Displays**. Playback responds to sleep, wake and display changes, including displays that temporarily disappear during wake. Settings include pause on battery, power saving, launch at login, update checks, and interface sizes of 100%, 125% and 150%. The library offers video quality and WSS resolution and frame-rate controls.
- **Performance diagnostics.** Use **Performance Diagnostics** in the library’s three-dot menu to inspect native WSS playback on a selected display. It shows frame rates and timings, with Wupsy process CPU, process memory and Metal memory in the expanded details. Measurement runs while the panel is open.

## Supported wallpaper formats

| Type | Files and projects | Playback |
| --- | --- | --- |
| Static image | PNG, JPEG / JPG, HEIC, TIFF | Static wallpaper |
| Animated GIF | GIF | Animated wallpaper |
| Video | MP4, MOV, M4V | Looping playback with Original, Balanced and Eco options |
| Local web | A single self-contained HTML file, or a project folder with `index.html` at its top level | HTML, CSS and JavaScript; local resources with folder import |
| Native WSS scene | Project folder containing `scene.wss.json`, or the manifest with its project assets | Native editor, live preview and static or animated desktop playback |

GIF animation, MP4 playback with quality settings, and local web wallpapers were tested on macOS 26 and 27. PNG and JPEG were also tested with automatic wallpaper changes. Video requires a macOS-compatible codec such as H.264 or HEVC. MOV and M4V are accepted by the importer and have not yet been tested. Balanced and Eco can create optimized copies in a size-limited cache.

A selected HTML file is imported **alone**; nothing else from its folder is copied. If a web wallpaper uses further local files such as stylesheets, scripts or images, import its whole project folder, with `index.html` at the top level. Folder import copies everything in the folder, so select only a folder that belongs to the wallpaper.

Web wallpapers play local projects on the desktop. Their scripts may access the network. WSS projects require their referenced assets. WSS errors during import, wallpaper preparation or editor opening provide guidance and copyable technical details. Wallpaper Engine projects, PKG/TEX files and arbitrary external shaders are unsupported. Older Wupsy versions may reject scenes that use newer features. Use only content you have permission to use. Personal wallpaper photos and masks are not included. [Scene support](docs/formats/SCENE-SUPPORT.md) · [WSS format](docs/formats/WSS-SCENE-FORMAT.md)

## Built-in wallpaper editor

Create a WSS scene, open an existing project, or open a managed static wallpaper as an editable draft. The editor accepts PNG, JPEG, HEIC and TIFF files that contain exactly one image. Wupsy saves eligible JPEGs without recompression and strips metadata such as camera, capture time and location. This is not a comprehensive privacy guarantee. Other supported images are converted to standard sRGB PNG, losing HDR and wide-gamut fidelity. The editor rejects incomplete JPEGs. The first save of a draft can add a new scene or replace the library entry while keeping its order, favorite status and playlist references. Imported originals remain intact.

Arrange, rename, duplicate, show or hide layers. The layer list shows the front layer at the top: upper rows appear in front of lower rows. Move, resize and rotate image layers, adjust opacity, and combine image effects in an ordered stack. Paint masks for supported effects to choose where they appear. With Flow you can also paint movement directions and regions. Copy and paste colors between color fields and scenes, as HEX values or in Wupsy's own format that keeps the exact color. The editor shows a clear message when a resource limit prevents adding or saving something. Use the static canvas to arrange the scene and Live Preview to check animation; while it is paused, you can step through it frame by frame. Undo and Redo let you revise edits. Save updates the project. Wupsy then removes unused files from it only if it can safely tell that they are no longer needed; other files stay for now or permanently. Save As creates an independent copy, and Revert restores the last saved scene. The macOS color panel can occasionally fail to pass a new Starfield color to the editor. [Editor guide](docs/anleitungen/EDITOR.md)

**Preview and input.** In the paused expanded Live Preview, press ← or → to step back or forward one frame. For interdependent Slime settings and bubble radii, Wupsy offers to adjust related values together or explains why a change is unavailable.

**Reset.** In every effect you can return [single settings](docs/anleitungen/EDITOR.md#reset-single-settings) or the [whole effect](docs/anleitungen/EDITOR.md#reset-a-whole-effect) to the defaults. One **⌘Z** undoes it.

**Automatic drafts.** While you edit, Wupsy keeps a draft of your unsaved changes in the background. If Wupsy ends unexpectedly, you can restore the draft after the next start. Changes from the last few seconds may be missing. A draft never changes the saved wallpaper and does not replace saving or a library backup. [Automatic drafts](docs/anleitungen/EDITOR.md#automatic-drafts)

**Image layers.** Outside text and number fields, press **⌘V** to paste a copied image as a new layer. Under **Animation**, choose continuous or pendulum motion around X, Y or Z. [Image rotation](docs/anleitungen/EDITOR.md#image-rotation-rotate-image-layers) is a property of the image layer.

**Path tools.** Draw and extend Bézier paths, smooth anchors, move, scale, rotate or mirror the curve and drag depth marks directly on the path. [Transfer paths](docs/anleitungen/MUSIC-NOTES.md#copy-and-paste-a-path) between Music Notes, Particles and Slime surface flow. Fit the shape proportionally or paste it at its original position, optionally including perspective and depth changes. Slime requires an open path. Use the layer list context menu to [link paths](docs/anleitungen/MUSIC-NOTES.md#link-paths), also with text along a path. Shape changes then apply to the entire group. Each layer keeps its own effect settings.

**Magnetic snapping** helps you place images: while you move an image layer, it snaps to the edges and middle lines of the canvas. By default only the visible content counts, so transparent margins are ignored. You can switch to the full image bounds, turn snapping off with the magnet button or hold **⌘** while dragging to suspend it.

Use the gauge in Live Preview to open optional frame, CPU and memory diagnostics for the editor preview. Its measurements run independently of desktop diagnostics and stop when closed.

| Native effect or layer | What it does |
| --- | --- |
| **Flow** | Directional motion across an image, with paintable directions and regions |
| **Ripple** | Animated wave distortion in an image |
| **Clouds** | Animated cloud patterns on an image |
| **Fog** | A standalone fog layer between other layers, with adjustable density, softness, structure, height, color and drift. Paint or import a mask to reveal, hide or attenuate fog in parts of the scene |
| **Rain** | Animated rain in a configurable scene region |
| **Storm** | Lightning, with optional illumination of the full scene |
| **Starfield** | Stars with twinkle and drift, optional shooting stars and a procedural Milky Way |
| **Music Notes** | Animated notes and optional staff lines on straight, elliptical or editable Bézier paths, with depth relative to an image layer and perspective along open paths. Up to 16 layers share a limit of 512 notes. Staff lines on open paths can extend to the image edge. Give the notes a gradient, one of six textures, your own image or a raised effect with light, material and relief or engraved patterns |
| **Text** | Your own text, also with several lines, in the fonts of your Mac: fixed, moving, as single characters or along a path. With gradients, surface images and the raised effect, as for Music Notes |
| **Particles** | Spread dots and stars across the scene, in a rectangle, around a point or along a line or curve. Keep them still or let them drift, move in a direction or follow a path. Add gradients, halos and twinkle. Use depth changes on paths and perspective on open tracks. A light band with optional texture also works without particles |
| **Bubbles** | Decorative, air or soap bubbles from the whole scene, a region, a line, a point or a mask. Add iridescence, refraction and bursts with optional droplets |
| **Slime** | Gooey hanging threads, single falling drops or slime flowing along a path of your own |
| **Slime Puddle** | A pool with a generated or painted shape that takes in drops and reacts to them |
| **Cursor Trail** | A trail that follows the pointer during live preview or playback and fades on its original display after the pointer leaves |

### Slime and Slime Puddle

- **Slime** has three modes. **Hanging Thread** grows a filament that breaks off and pulls back, with an anchor you can hide. **Direct Drop** lets single drops fall. **Surface Flow** runs along an editable path, with perspective, passes in front of and behind an image layer, and shrinking, dripping or draining at its end.
- Shape the look and rhythm with colors, opacity, gloss, sizes, timing and seeded variation. Drops can start at a point or across a rectangle with several independent drip sources. Hanging threads and direct drops can send their drops to a target puddle.
- A **Slime Puddle** takes in falling drops that hit it when it sits below their source in the layer list. Paint your own shape or use a generated one, choose a soft, heavy or ringing reaction and add splashes if you like. For a painted shape, draw drain openings on a separate mask.
- Optional **Refraction** with adjustable strength bends what lies behind slime and puddles. It is off by default, shows best with translucent material over a textured background and needs additional graphics memory.

Older versions that support Slime can still reject scenes with drains or target puddles.

[All guides](docs/anleitungen/GUIDE.md#guides-for-every-topic) · [Particles](docs/anleitungen/PARTICLES.md) · [Bubbles](docs/anleitungen/BUBBLES.md) · [Slime guide](docs/anleitungen/SLIME.md) · [Music Notes guide](docs/anleitungen/MUSIC-NOTES.md) · [Effect index](docs/effects/WSS-EFFECTS.md) · [Cursor Trail](docs/effects/WSS-TRAIL.md)

## Desktop widgets

Add widgets for time, date, CPU usage, estimated memory use and network activity. Choose **Edit on desktop** to arrange enabled widgets, then choose **Done**. You can also create a local HTML/CSS widget and import or export its package. Custom widgets run offline. [Widget package guide](docs/formats/WIDGETS.md)

## Data and backups

Wupsy uses `~/Library/Application Support/Wupsy`, `~/Library/Caches/Wupsy` and the preference domain `com.wirdschonsoftware.wupsy`. It does not search for or migrate Ambient data. Native scenes are stored under `Wallpapers/WSS/`, media under `Wallpapers/Media/` and web wallpapers under `Wallpapers/Web/`.

Create and restore library backups from Settings. Backups are unencrypted and can contain private media, web sources and metadata. Store them privately. Restore replaces the library after confirmation, handles open editor sessions and requires restarting Wupsy. It leaves backed-up wallpapers and playlists inactive. Backups capture saved projects without unsaved editor drafts or Undo history. To restore a backup, Wupsy must also support the scene features inside it. [Backup format](docs/formats/BACKUP-FORMAT.md) · [Restore safety](docs/formats/RESTORE-TRANSACTION.md)

Back up your library before updating and keep that backup in case you want to return to your previous version. Wupsy 0.11.1 and earlier reject scenes and backups with text layers and with gradients, the raised effect or [further new settings of Music Notes](docs/anleitungen/MUSIC-NOTES.md#older-wupsy-versions), even if these are turned off. Wupsy 0.10.0 and earlier may also reject backups containing linked paths or Music Notes surfaces. If filenames contain decomposable characters such as ä or é, 0.10.0 and earlier cannot verify or restore new backups.

## Build

For a source build, use Xcode with a Swift 6 toolchain selected by xcode-select. The build uses `swiftbuild` to compile localization resources:

```sh
swift test --build-system swiftbuild --jobs 2
bash scripts/build-app.sh
open dist/Wupsy.app
```

The package uses Swift 5 language mode, macOS system frameworks including system libarchive, and a pinned version of the Sparkle framework, which the first build downloads. Packaging targets arm64; Intel distribution is not tested. Version is read from VERSION; build number is configured in scripts/config.sh.

For optional disk-image packaging, Python 3.11+ and the pinned layout tools are required:

```sh
python3 -m venv .venv
.venv/bin/pip install -r scripts/requirements-dmg.txt
LAYOUT_PYTHON="$PWD/.venv/bin/python" bash scripts/build-dmg.sh
```

See [distribution and signing](docs/releases/DISTRIBUTION.md). Development builds need no signing secrets. [Contributing](CONTRIBUTING.md) covers checks and code layout; [security guidance](SECURITY.md) covers reporting and content trust.

[Project guide](PROJECT.md) · [Architecture](docs/ARCHITECTURE.md)

## License and origin

Wupsy is an independently developed fork of [Ambient](https://github.com/Claude-Reverser/Ambient), by Claude-Reverser and contributors. The original [MIT license and copyright](LICENSE) are retained. See [third-party notices](THIRD-PARTY-NOTICES.md) for current attribution and historical provenance limits.

Wupsy uses the open-source [Sparkle](https://sparkle-project.org/) framework for automatic update installation. Many thanks to the developers and contributors of the Sparkle project.

The three specifically listed WSS branding graphics and their technical icon/background representations have separate usage rules: [Deutsch](BRANDING.md) / [English](BRANDING.en.md), with [Brand/LICENSE](Brand/LICENSE). Unchanged official apps, DMGs and unchanged official source copies may be redistributed with their graphics and notices. Modified builds/forks must replace or remove those official graphics unless separately permitted, subject to pre-existing rights. This does not restrict MIT-licensed code or retroactively restrict Ambient assets; no exclusive AI-art copyright or registered trademark is claimed.
