# Godot Design Editor

A vector design editor built with [Godot 4.8](https://godotengine.org) and GDScript. Its layout and interaction model follow the conventions of today's browser-based design tools (Figma's UI3 in particular): layers on the left, a design panel on the right, and a floating tool bar over an infinite canvas. Icons, styling and naming are original.

![Editor screenshot](docs/screenshot.png)

## Running

1. Install [Godot 4.8](https://godotengine.org/download) (the standard build; no .NET needed).
2. Open `project.godot` in Godot and press **F5**, or run `godot --path .` from this folder.

## What works today

- **Window chrome:** a dark tab strip along the top with a Home tab (recent files with thumbnails, new and open) and one tab per open file (each its own document and undo history; hover to close, middle-click to close, drag to reorder, unsaved files marked with a dot), a navigation rail on the left (Layers, Find), a file header with the main menu and file actions, Minimize UI (Shift + \\) and Show/Hide UI (Ctrl + \\), and side panels you can resize by dragging their inner edge.
- **Quick actions:** the Actions button in the tool bar, or Ctrl + K / Ctrl + /, opens a searchable list of every command.
- **View options** in the zoom menu: pixel grid, rulers (Shift + R) and outline mode (Ctrl + Y).

- **Infinite canvas** with scroll to pan, Ctrl/Cmd+scroll or pinch to zoom around the pointer, Space-drag, middle-drag or the Hand tool to pan, and a pixel grid from 800% zoom.
- **Shapes:** rectangles (with corner radius), ellipses and lines. Drag to draw, click to place a default size, Shift to constrain, Alt to draw from the centre. The tool returns to Move after drawing.
- **Frames:** draw with the Frame tool (F or A); a frame drawn around layers takes them in, and shapes drawn inside a frame go into it. Frames clip their contents (toggle **Clip content** in the design panel), show their name above the canvas (click or drag it to grab the frame), and can nest. Dragging a layer onto a frame moves it in; dragging it off moves it out. Resizing a frame keeps its children's size and their offset from its top-left corner.
- **Groups:** Ctrl+G groups the selection, Ctrl+Alt+G wraps it in a frame, Ctrl+Shift+G ungroups (or removes a frame, keeping its contents). A group always fits its children, scales them when resized, and disappears when its last child leaves.
- **Selection:** click, Shift-click, marquee; hover outlines; selection handles with a live size label. A click picks a whole group or nested frame, while top-level frames let clicks through to their children. Double-click goes one level in, Ctrl-click picks the innermost layer, Enter selects children, Shift+Enter or Esc selects the parent, and a marquee started inside a top-level frame selects within it.
- **Move and resize:** drag to move (Shift locks the axis, Alt-drag duplicates), corner and edge handles to resize one or many layers (Shift keeps proportions, Alt resizes from the centre), line end points with 45° snapping, arrow-key nudges (Shift for 10 px).
- **Text:** the Text tool (T) makes auto width text with a click or a fixed-size box with a drag. Double-click a text layer (or press Enter) to edit it on the canvas, with caret, mouse and keyboard selection, word jumps, clipboard and its own undo while typing; Escape or a click outside finishes, and text left empty is removed. Auto width text grows as you type, auto height text wraps at its width, and fixed boxes keep their size. Dragging a text layer's side switches it to auto height and dragging its height fixes the box, as in other design tools. Text layers are named after their content until renamed.
- **Typography:** font family (Inter is bundled, plus any installed font, with search), style (Thin to Black, with italics), size, line height (Auto, px or %), letter spacing, horizontal alignment including justify, vertical alignment, and auto width / auto height / fixed resizing in the Layout section. Text is drawn sharp at every zoom level.
- **Layers panel:** frontmost first, with children indented under their frame or group and arrows to expand or collapse them (selecting a nested layer on the canvas reveals it). Rename by double-click, drag to reorder, drop onto the middle of a frame or group row to move layers into it, hover to show and toggle visibility and lock.
- **Design panel:** align buttons, X, Y, W and H (with a lock-proportions toggle) for one layer or a whole selection (X and Y measured from the parent frame), opacity, corner radius, fill and stroke (colour, hex, opacity, weight), and the page background when nothing is selected. Drag a field's label to scrub its value; fields accept math like `120/2`.
- **Undo/redo** for every edit, plus copy, cut, paste, duplicate, delete and layer ordering.
- **Files:** save and open `.gdesign` documents (JSON), with an unsaved-changes prompt.

## Keyboard shortcuts

On macOS, Cmd replaces Ctrl and Option replaces Alt.

| Action | Shortcut |
| --- | --- |
| Move / Hand tool | V / H |
| Frame | F or A |
| Rectangle / Ellipse / Line | R / O / L |
| Text tool / edit selected text | T / Enter |
| Bold / Italic | Ctrl + B / Ctrl + I |
| Font size up / down | Ctrl + Shift + . / Ctrl + Shift + , |
| Pan | Space + drag, middle-drag, scroll |
| Zoom | Ctrl + scroll, pinch, Ctrl + = / Ctrl + - |
| Zoom to 100% / fit / selection | Shift + 0 / Shift + 1 / Shift + 2 |
| Undo / Redo | Ctrl + Z / Ctrl + Shift + Z |
| Copy / Cut / Paste / Duplicate | Ctrl + C / X / V / D |
| Delete | Delete or Backspace |
| Select all (at the current level) / none | Ctrl + A / Esc |
| Group / Frame selection / Ungroup | Ctrl + G / Ctrl + Alt + G / Ctrl + Shift + G |
| Select children / parent | Enter / Shift + Enter (or Esc) |
| Select inside a group | Double-click, or Ctrl + click for the innermost layer |
| Bring forward / backward | Ctrl + ] / Ctrl + [ |
| Bring to front / back | Ctrl + Alt + ] / Ctrl + Alt + [ |
| Show/hide, lock/unlock | Ctrl + Shift + H / Ctrl + Shift + L |
| Align left / h-center / right | Alt + A / Alt + H / Alt + D |
| Align top / v-center / bottom | Alt + W / Alt + V / Alt + S |
| Rulers / Outlines / Pixel grid | Shift + R / Ctrl + Y / Shift + ' |
| Find layers / Quick actions | Ctrl + F / Ctrl + K |
| Minimize UI / Hide UI | Shift + \\ / Ctrl + \\ |
| New tab / Close tab / Next tab | Ctrl + N / Ctrl + W / Ctrl + Tab |
| New / Open / Save / Save as | Ctrl + N / O / S / Shift + S |

## Project layout

```
scripts/model/      DesignNode (a layer), DesignDocument (ordered layer tree, file format),
                    TextLayout (line wrapping, carets) and FontLibrary (fonts)
scripts/editor/     AppState: selection, tools, undo/redo, clipboard, file state;
                    TextEditSession: editing a text layer on the canvas
assets/fonts/       Inter, bundled under the SIL Open Font License
scripts/ui/         CanvasView, LayersPanel, PropertiesPanel, NumberField, theme and icons
scripts/main.gd     Window layout, menus, shortcuts, dialogs
tests/run_tests.gd  Headless tests (model, undo, and a scripted UI session)
tools/screenshot.gd Renders the screenshot above
```

The model knows nothing about the UI. Every edit goes through `AppState` as one of four operations (insert layers, remove layers, set properties, reorder), each recorded in Godot's `UndoRedo`. Frames and groups fit the same scheme: a layer's container is just its `parent_id` property, layers keep absolute coordinates, and structural edits such as grouping are recorded as a diff of those four operations (`AppState.commit_structure`). Frames clip by intersecting outlines with `Geometry2D`. Shapes expose polygon outlines, so boolean operations can later build on `Geometry2D`, and the small set of operations is the natural unit to sync for multiplayer.

## Tests

```
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
```

The same commands run in GitHub Actions on every pull request.

## Not built yet

Auto layout and constraints, rotation, vector path editing and boolean operations, mixed styles inside one text layer, text decoration and case, images, components, export, and real-time collaboration.
