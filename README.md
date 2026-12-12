# Godot Design Editor

A vector design editor built with [Godot 4.8](https://godotengine.org) and GDScript. Its layout and interaction model follow the conventions of today's browser-based design tools (Figma's UI3 in particular): layers on the left, a design panel on the right, and a floating tool bar over an infinite canvas. Icons, styling and naming are original.

![Editor screenshot](docs/screenshot.png)

## Running

1. Install [Godot 4.8](https://godotengine.org/download) (the standard build; no .NET needed).
2. Open `project.godot` in Godot and press **F5**, or run `godot --path .` from this folder.

## What works today

- **Infinite canvas** with scroll to pan, Ctrl/Cmd+scroll or pinch to zoom around the pointer, Space-drag, middle-drag or the Hand tool to pan, and a pixel grid from 800% zoom.
- **Shapes:** rectangles (with corner radius), ellipses and lines. Drag to draw, click to place a default size, Shift to constrain, Alt to draw from the centre. The tool returns to Move after drawing.
- **Selection:** click, Shift-click, marquee; hover outlines; selection handles with a live size label.
- **Move and resize:** drag to move (Shift locks the axis, Alt-drag duplicates), corner and edge handles to resize one or many layers (Shift keeps proportions, Alt resizes from the centre), line end points with 45° snapping, arrow-key nudges (Shift for 10 px).
- **Layers panel:** frontmost first, rename by double-click, drag to reorder, hover to show and toggle visibility and lock.
- **Design panel:** X, Y, W and H for one layer or a whole selection, opacity, corner radius, fill and stroke (colour, hex, opacity, weight), and the page background when nothing is selected. Drag a field's label to scrub its value; fields accept math like `120/2`.
- **Undo/redo** for every edit, plus copy, cut, paste, duplicate, delete and layer ordering.
- **Export:** an Export section at the bottom of the design panel adds export settings to the selected layers (or the page when nothing is selected), each with a scale (`0.5x`–`4x`, any typed multiplier, or a fixed width/height such as `512w`), a file-name suffix and a format (PNG, JPG or SVG). The Export button writes every selected layer with its own settings; File ▸ Export… (Ctrl+Shift+E) lists everything in the file that has export settings. Settings are saved with the file and undoable. Exports include strokes and use a transparent background for layers.
- **Files:** save and open `.gdesign` documents (JSON), with an unsaved-changes prompt.

## Keyboard shortcuts

On macOS, Cmd replaces Ctrl and Option replaces Alt.

| Action | Shortcut |
| --- | --- |
| Move / Hand tool | V / H |
| Rectangle / Ellipse / Line | R / O / L |
| Pan | Space + drag, middle-drag, scroll |
| Zoom | Ctrl + scroll, pinch, Ctrl + = / Ctrl + - |
| Zoom to 100% / fit / selection | Shift + 0 / Shift + 1 / Shift + 2 |
| Undo / Redo | Ctrl + Z / Ctrl + Shift + Z |
| Copy / Cut / Paste / Duplicate | Ctrl + C / X / V / D |
| Delete | Delete or Backspace |
| Select all / none | Ctrl + A / Esc |
| Bring forward / backward | Ctrl + ] / Ctrl + [ |
| Bring to front / back | Ctrl + Alt + ] / Ctrl + Alt + [ |
| Show/hide, lock/unlock | Ctrl + Shift + H / Ctrl + Shift + L |
| Hide panels | Ctrl + \\ |
| New / Open / Save / Save as | Ctrl + N / O / S / Shift + S |
| Export… | Ctrl + Shift + E |

## Project layout

```
scripts/model/      DesignNode (a layer) and DesignDocument (ordered layers, file format)
scripts/export/     DesignExporter: export settings, SVG writer, PNG/JPG rasterizing
scripts/editor/     AppState: selection, tools, undo/redo, clipboard, file state
scripts/ui/         CanvasView, LayersPanel, PropertiesPanel, ExportSection, ExportDialog, NumberField, theme and icons
scripts/main.gd     Window layout, menus, shortcuts, dialogs
tests/run_tests.gd  Headless tests (model, undo, and a scripted UI session)
tools/screenshot.gd Renders the screenshot above
```

The model knows nothing about the UI. Every edit goes through `AppState` as one of four operations (insert layers, remove layers, set properties, reorder), each recorded in Godot's `UndoRedo`. Shapes expose polygon outlines, so boolean operations can later build on `Geometry2D`, and the small set of operations is the natural unit to sync for multiplayer.

Export writes every layer as SVG and rasterizes PNG and JPG from that SVG with Godot's built-in SVG renderer, so bitmap and vector output match and export works without a GPU (the tests run it headless). A new layer type exports by adding a branch to `DesignExporter.node_to_svg()` and, if it paints outside its bounds, to `render_bounds()`; closed shapes that implement `get_outline()` are covered by a generic path fallback.

## Tests

```
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
```

The same commands run in GitHub Actions on every pull request.

## Not built yet

Frames and groups, rotation, vector path editing and boolean operations, text, images, components, and real-time collaboration.
