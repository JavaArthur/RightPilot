# RightPilot artwork

The 1.4 icon combines a white folded pointer, an amber click mark and a blue tile.
The shapes and gradients are original AppKit paths. From the repository root,
run `swift scripts/draw-icon.swift` to regenerate the 1024 px transparent PNG.
The normal build converts the master to the macOS iconset and ICNS. The host
and Finder extension share the same master. Menu actions use template symbols
so that macOS chooses the contrast for selection and appearance.
