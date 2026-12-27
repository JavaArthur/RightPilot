# RightPilot artwork

The app icon shows a white cursor beside menu rows on a blue tile. The top
row is amber. The small version uses two heavier rows and a solid pointer.
Both drawings use original AppKit paths.

Run `swift scripts/draw-icon.swift` from the repository root to regenerate
`Resources/AppIcon.png` (1024 px) and `Resources/AppIconSmall.png` (256 px).
The iconset uses the small drawing at 16 and 32 points at both display scales.
The host and extension each declare and include the resulting AppIcon.icns.

The settings UI and Finder menu load the corresponding PNG directly.
The menu bar and Finder toolbar use a monochrome template in
`Shared/PilotArtwork.swift` so macOS controls contrast. Keep this silhouette
in sync with the small drawing.

Refresh the bundle directory dates after incremental builds. Updating an
inner file alone can leave macOS serving the previous icon. When validating
an upgrade, compare the installed artwork with the icon returned by
`NSWorkspace.icon(forFile:)` and the running application's icon.
