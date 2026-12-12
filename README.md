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
- **Shapes:** rectangles, ellipses, lines, arrows, polygons and stars, all from the shape tool menu in the tool bar. Polygons and stars have a point count (3 to 60), stars an inner radius ratio, and rectangles, polygons and stars take a corner radius. Lines have start and end points (line, triangle, reversed triangle, circle and diamond arrows, round and square caps) with a swap button; the Arrow tool draws a line with a line arrow at its end. Drag to draw, click to place a default size, Shift to constrain, Alt to draw from the centre. The tool returns to Move after drawing.
- **Pen and pencil:** the pen (P) draws bezier paths: click for corner points, drag for curves (Alt moves only the outgoing handle, Shift snaps to 45°), click the first point to close, and Enter or Esc to finish; Backspace removes the last point while drawing. The pencil (Shift+P) draws freehand and smooths the stroke into a bezier path.
- **Point editing:** Enter or double-click a vector layer to edit its points. Rectangles, ellipses, polygons, stars and lines turn into vector paths when you do (one undo step), keeping their paint and rotation. Click, Shift-click or drag a marquee to select points; drag points, segments or handles (handles stay mirrored unless you hold Alt); Ctrl/Cmd-drag a point to bend out handles; double-click a point to switch corner and smooth; double-click a segment to add a point; arrow keys nudge; Delete removes points. With the pen active, click a segment to add a point or an open end to keep drawing. Enter or Esc stops editing.
- **Frames:** draw with the Frame tool (F or A); a frame drawn around layers takes them in, and shapes drawn inside a frame go into it. Frames clip their contents (toggle **Clip content** in the design panel), show their name above the canvas (click or drag it to grab the frame), and can nest. Dragging a layer onto a frame moves it in; dragging it off moves it out. Resizing a frame moves and stretches its children according to their constraints (see below).
- **Sections:** the Section tool (Shift + S, also in the frame button's menu in the tool bar) draws a titled region of the canvas; drawn around frames, it takes them in, and Object ▸ Wrap in section (Ctrl + Alt + S) wraps the selected frames in one with some room around them. A section has a fill and its name in a pill inside its top-left corner: click the pill to select the section and drag it to move the section with everything in it. A click on its empty background selects it and a drag there draws a marquee inside it, and frames directly in a section act as top-level frames (with name labels). Dragging a frame into or out of a section adds or removes it; resizing a section leaves its contents where they are. Sections sit on the page or inside other sections, never inside frames or groups, and are not turned, flipped or clipped. Ctrl + Shift + G removes a section and keeps its contents.
- **Slices:** the Slice tool (S) draws an export-only region. A slice paints nothing (a faint dashed outline shows where it is, picked by its edge so layers under it stay clickable) and starts with a 1x PNG export setting; exporting it writes everything on the page that shows inside its box, with a transparent background, whatever frame the slice sits in.
- **Masks:** Use as mask (Ctrl + Alt + M, or the Object and right-click menus) turns one layer into a mask for the layers above it in the same frame or group (up to the next mask), or groups several layers into a "Mask group" whose bottom layer becomes the mask, so the group fits the mask. The mask itself is not painted; Ctrl + Alt + M on a mask (or Release mask) turns it back into an ordinary layer. Alpha masks (the default) show what is under their painted, opaque parts, vector masks use only the outline, and luminance masks use brightness, chosen from the Mask row the design panel shows for a mask. In the layers panel a mask and its group carry a mask icon and the layers it clips hang off a thin line. Masked layers are only picked inside the mask. On the canvas a mask clips to its outline and fades by its opacity and fill opacity; PNG, JPG and SVG exports use real SVG masks, so gradients in a mask fade exactly.
- **Auto layout:** Shift+A turns on auto layout for a selected frame, or wraps the selection in a new auto layout frame; the direction, gap and padding are guessed from how the layers are arranged, and the children are put in reading order. Alt+Shift+A turns it off and leaves the children where they are. In the design panel the Layout section becomes **Auto layout**, with vertical, horizontal and wrap buttons, a 3 × 3 alignment box, the gap (or Auto for space between), the gap between wrapped rows, and horizontal and vertical padding (or each side on its own). Under W and H, each axis can be **Fixed**, **Hug** (auto layout frames and text, where hug means auto width or auto height) or **Fill** (children of auto layout frames share the space left over). Frames hug or fill inside each other, so nested layouts update together. Drag a child to reorder it (the other children make room, and a bar shows where it will land), drag layers in or out of the frame, or use the arrow keys to move a child along the flow. Hidden children take no room, and the **Absolute position** button in the Position header takes a child out of the flow. Resizing a hugging or filling side by hand makes it fixed.
- **Constraints:** children of ordinary frames (and absolutely positioned children of auto layout frames) have horizontal constraints (Left, Right, Left and right, Center, Scale) and vertical ones (Top, Bottom, Top and bottom, Center, Scale), set from the diagram or the menus in the Position section. They apply whenever the frame is resized, on the canvas or in the design panel, through nested frames too; hold Ctrl/Cmd while resizing to leave the children where they are.
- **Groups:** Ctrl+G groups the selection, Ctrl+Alt+G wraps it in a frame, Ctrl+Shift+G ungroups (or removes a frame, keeping its contents). A group always fits its children, scales them when resized, and disappears when its last child leaves.
- **Boolean operations:** select two or more layers and choose Union, Subtract, Intersect or Exclude from the boolean button at the top of the design panel, the Object menu, the right-click menu or Alt+Shift+U / S / I / E. The result is a boolean group: its children stay editable (move, resize, rotate or reshape them, or hide one to leave it out) and the result updates live, while the group paints the combined shape with its own fill and stroke (taken from the frontmost layer for union and intersect, the backmost for subtract and exclude). With a boolean group selected, choosing another operation changes it. In the layers panel a boolean group shows its operation's icon and expands like a group; a click selects the whole group and a double-click goes inside. Curves stay curves in the result, and boolean groups can be nested. Ungroup (Ctrl+Shift+G) gives the children back.
- **Flatten:** Ctrl+E (or Flatten in the same menus) turns the selection into one editable vector layer: a shape keeps its rotation, a boolean group becomes its result, a group the union of its contents, text its glyph outlines, and several layers merge into one vector in place of the frontmost. Vector layers can hold several separate sub-paths (with holes), which point editing, export and hit testing all follow.
- **Selection:** click, Shift-click, marquee; hover outlines; selection handles with a live size label. A click picks a whole group or nested frame, while top-level frames let clicks through to their children. Double-click goes one level in, Ctrl-click picks the innermost layer, Enter selects children, Shift+Enter or Esc selects the parent, and a marquee started inside a top-level frame selects within it.
- **Move and resize:** drag to move (Shift locks the axis, Alt-drag duplicates), corner and edge handles to resize one or many layers (Shift keeps proportions, Alt resizes from the centre), line end points with 45° snapping, arrow-key nudges (Shift for 10 px).
- **Text:** the Text tool (T) makes auto width text with a click or a fixed-size box with a drag. Double-click a text layer (or press Enter) to edit it on the canvas, with caret, mouse and keyboard selection, word jumps, clipboard and its own undo while typing; Escape or a click outside finishes, and text left empty is removed. Auto width text grows as you type, auto height text wraps at its width, and fixed boxes keep their size. Dragging a text layer's side switches it to auto height and dragging its height fixes the box, as in other design tools. Text layers are named after their content until renamed.
- **Typography:** font family (Inter is bundled, plus any installed font, with search), style (Thin to Black, with italics), size, line height (Auto, px or %), letter spacing, horizontal alignment including justify, vertical alignment, and auto width / auto height / fixed resizing in the Layout section. Text is drawn sharp at every zoom level.
- **Rich text:** select part of a text layer while editing it and change its font, style, size, line height, letter spacing or colour from the design panel; with just a caret, the change applies to what you type next. Typed text continues the style before the caret. With the layer selected, properties whose characters differ show **Mixed**, and a new value applies to the whole layer. The Type settings button next to the alignment controls opens decoration (underline, strikethrough), letter case (upper, lower, title), list style (bulleted, numbered), paragraph spacing and paragraph indent. In a list, Enter starts a new item, Enter on an empty item ends the list, and Backspace at the start of an item removes its marker. A line is as tall as its largest text. Text that crosses the edge of a clipping frame is cut at the edge, and styled text exports with every colour, underline and list marker.
- **Rotate and flip:** drag just outside a corner of the selection to rotate it about its centre (Shift snaps to 15°). A rotated layer keeps its own handles, so resizing follows its sides. Flip horizontally or vertically with Shift+H / Shift+V, the Object menu or the design panel, which also has a rotation field and a rotate 90° button. A multi-layer selection rotates and flips around its shared centre, and frames and groups turn their children with them.
- **Snapping and smart guides:** moving, resizing, drawing, pen points and point editing snap to the edges and centres of other layers and of the parent frame, with red guide lines and crosses at the aligned points. Layers also snap to equal spacing with their neighbours, shown as gap markers with the distance. Hold Alt with a selection to measure the distance to the layer under the pointer, or to the edges of the frame it sits in. Hold Ctrl while dragging to turn snapping off for that drag. Snap to pixel grid (Ctrl + Shift + ') and Snap to objects can be switched off in the View menu.
- **Pages:** a Pages section above the layers. Add a page with +, click to switch, double-click to rename, drag to reorder, right-click to duplicate or delete, and Page Up / Page Down to step through pages. Each page has its own layers, background, selection and view position. Collapse the section to just the open page's name, or drag its bottom edge to resize it. Layers copy and paste between pages, and undo returns to the page an edit was made on.
- **Components and instances:** Ctrl + Alt + K turns the selection into a main component (a frame becomes one in place, a group is replaced by a component holding its layers, anything else is wrapped in a new component); Object ▸ Create multiple components makes one per selected layer. Copy and paste, duplicate or Alt-drag a main component to get an instance, or open the **Assets** tab on the navigation rail, which lists the file's components by page with previews, and drag one onto the canvas (or double-click it). Instances follow every change to their main component, on any page, including added, removed and reordered layers and nested instances. Changing an instance's fill, stroke, text, visibility and other looks (or its size) is kept as an override; position and structure inside an instance come from the main component, so layers inside it cannot be moved, deleted or regrouped. A click selects the whole instance and a double-click goes inside. The design panel shows the component an instance comes from with Go to main component, Reset all changes and Detach instance (Ctrl + Alt + B), also in the Object and right-click menus. Components and instances have their own purple markers in the layers panel, on the canvas labels and outlines.
- **Styles:** reusable colour, text and effect styles. With nothing selected the design panel lists the file's text, colour and effect styles (grouped by the part of their name before a "/", as in `Brand/Primary`), with + to add one; click a style to edit its name, description and values, or right-click to duplicate or delete it. With a selection, the styles button (four dots) in the Fill, Stroke, Typography and Effects headers opens a searchable list: pick a style to apply it, or + to create one from the selection. A layer that uses a style shows the style's name in place of its values, with a detach button that keeps the values. Editing a style updates every layer that uses it, on every page; changing a styled value by hand detaches that style.
- **Variables:** colour, number, string and boolean variables in collections, each collection with any number of modes (Light and Dark, say). Edit → Open variables (or Local variables in the design panel with nothing selected) opens the variables window: collections on the left, and a table with a row per variable and a column per mode. Add variables with + Create variable, rename by clicking the name (a "/" groups them), edit values in place, right-click a value to make it an alias of another variable, and right-click a mode's header to rename it, make it the default or delete it. Bind variables to fills and strokes (from the style list or a bound paint's name), to width, height, corner radius, opacity, stroke weight, auto layout gap and padding, font size, line height, letter spacing and paragraph spacing (hover a field and click the hexagon), and to text content (the hexagon in the Typography header). Bound fields show the variable's name. The modes button in the Appearance header sets which mode a frame or layer uses for each collection; everything inside follows it, and Auto inherits from the parent frame or the page (set the page's modes with nothing selected). Instances can use a different mode from their main component. Typing a new value into a bound field detaches the variable.
- **Variants:** select main components and use Object ▸ Combine as variants to put them in a component set, shown on the canvas with a dashed purple outline. Each variant's name lists its property values (`Size=Large, State=Hover`); names like `Button/Primary` become a set named Button with the value Primary. Add variant (in the component section, the Object menu or the right-click menu) copies a variant below the others with a new value, and turns a standalone component into a set. Selecting the set lists its variant properties to rename or remove; selecting a variant lets you edit its own values. Instances of a set start as its top-left variant, are named after the set, and switch variants from a menu per property in the design panel, keeping changes on layers that share a name. The Assets tab lists a set as one entry.
- **Component properties:** the + in a component's or set's Properties section adds a boolean, text or instance swap property (or a variant property). Select a layer inside the component to apply a property to its visibility, its text, or, for a nested instance, which component it shows, or create one from the layer in one step. Instances show a switch, text field or component menu for each property, and nested instances can be swapped or switched to another variant inside an instance too. Changing a property's default updates the main component and every instance that has not picked its own value; Reset all changes clears picked values.
- **Swap instance:** click the component name at the top of an instance's design panel to swap it for any other component or set; overrides on layers with matching names carry over.
- **Layers panel:** frontmost first, with children indented under their frame or group and arrows to expand or collapse them (selecting a nested layer on the canvas reveals it). Rename by double-click, drag to reorder, drop onto the middle of a frame or group row to move layers into it, hover to show and toggle visibility and lock.
- **Design panel:** align buttons, X, Y, W and H (with a lock-proportions toggle) for one layer or a whole selection (X and Y measured from the parent frame; for one rotated layer, X/Y is its turned top-left corner and W/H its own size), rotation, opacity, corner radius, point count and star ratio, fill and stroke, and the page background when nothing is selected. Drag a field's label to scrub its value; fields accept math like `120/2`.
- **Fills, strokes and blend modes:** every layer has a stack of fills and a stack of strokes. Each row has a swatch, hex code or paint type, opacity, a show/hide eye and a remove button; + adds a paint and rows reorder by dragging their grip. The swatch opens a colour picker with Solid, Gradient and Image tabs: gradients are linear, radial, angular or diamond, with a stop bar (click to add a stop, drag to move, Delete to remove), flip and rotate buttons, and on-canvas handles to move, turn and stretch the gradient. Strokes sit inside, centred on or outside the outline, and each paint can be a gradient. The Appearance header holds the layer blend mode (Pass through, Normal, the darken, lighten and contrast groups, Difference, Exclusion, Hue, Saturation, Color and Luminosity, previewed while hovering), and each fill has its own blend mode in the picker. Text fills follow the characters: while editing, or when characters have their own colours, the Fill row shows and changes those colours. Files saved with a single fill and stroke open unchanged.
- **Images:** place images from the file picker (Ctrl + Shift + K, or the shape tool menu), by dragging files onto the window, or by pasting an image. With the place tool, click to drop each image at its natural size, drag to size it (proportions kept), or click a shape to fill it with the image. An image is a fill in the layer's stack: the Image tab of the picker has Fill, Fit, Crop and Tile modes, tile scale, 90° rotation and Replace image. Double-click an image layer (or use Adjust crop) to move and scale the image inside it; Esc or Enter finishes. Images are stored once per document, inside the `.gdesign` file, and travel with copy and paste.
- **Effects:** drop shadow, inner shadow, layer blur and background blur, several per layer, in an Effects section with + to add, a type menu, a show/hide eye and − to remove on each row. The row's settings button opens a popover with X/Y offset, blur, spread, colour and opacity, and (for drop shadows) "Show behind transparent areas". Effects work on every layer type, including frames and groups (cast by everything inside), turn with rotated layers, edit a whole multi-selection at once, are saved in the file, undo like any other edit, and are included in PNG, JPG and SVG exports (as standard SVG blur filters and masks).
- **Undo/redo** for every edit, plus copy, cut, paste, duplicate, delete and layer ordering.
- **Export:** an Export section at the bottom of the design panel adds export settings to the selected layers (or the page when nothing is selected), each with a scale (`0.5x` to `4x`, any typed multiplier, or a fixed width or height such as `512w`), a file-name suffix and a format (PNG, JPG or SVG). The Export button writes every selected layer with its own settings; File ▸ Export… (Ctrl+Shift+E) lists everything on the page that has export settings. Settings are saved with the file and undoable. Every layer type exports: frames clip their children, groups export their children, rotation and flips are kept, text goes out as outlines, image fills are embedded, gradients, stacked fills, stroke positions and blend modes are kept (angular and diamond gradients as embedded images, since SVG has no element for them). Layer exports include strokes and have a transparent background; page exports include the page background.
- **Files:** save and open `.gdesign` documents (JSON), with an unsaved-changes prompt. Files saved before pages existed open as a single page.

## Keyboard shortcuts

On macOS, Cmd replaces Ctrl and Option replaces Alt.

| Action | Shortcut |
| --- | --- |
| Move / Hand tool | V / H |
| Frame | F or A |
| Section / Slice | Shift + S / S |
| Wrap in section | Ctrl + Alt + S |
| Use as mask / release mask | Ctrl + Alt + M |
| Rectangle / Ellipse / Line / Arrow | R / O / L / Shift + L |
| Place image | Ctrl + Shift + K |
| Pen / Pencil | P / Shift + P |
| Edit points / stop editing | Enter / Enter or Esc |
| Text tool / edit selected text | T / Enter |
| Bold / Italic / Underline | Ctrl + B / Ctrl + I / Ctrl + U |
| Strikethrough | Ctrl + Shift + X |
| Bulleted / numbered list | Ctrl + Shift + 8 / Ctrl + Shift + 7 |
| Font size up / down | Ctrl + Shift + . / Ctrl + Shift + , |
| Pan | Space + drag, middle-drag, scroll |
| Zoom | Ctrl + scroll, pinch, Ctrl + = / Ctrl + - |
| Zoom to 100% / fit / selection | Shift + 0 / Shift + 1 / Shift + 2 |
| Undo / Redo | Ctrl + Z / Ctrl + Shift + Z |
| Copy / Cut / Paste / Duplicate | Ctrl + C / X / V / D |
| Delete | Delete or Backspace |
| Select all (at the current level) / none | Ctrl + A / Esc |
| Add / remove auto layout | Shift + A / Alt + Shift + A |
| Resize a frame without constraints | Ctrl while resizing |
| Group / Frame selection / Ungroup | Ctrl + G / Ctrl + Alt + G / Ctrl + Shift + G |
| Union / Subtract / Intersect / Exclude | Alt + Shift + U / S / I / E |
| Flatten | Ctrl + E |
| Select children / parent | Enter / Shift + Enter (or Esc) |
| Select inside a group | Double-click, or Ctrl + click for the innermost layer |
| Create component / Detach instance | Ctrl + Alt + K / Ctrl + Alt + B |
| Bring forward / backward | Ctrl + ] / Ctrl + [ |
| Bring to front / back | Ctrl + Alt + ] / Ctrl + Alt + [ |
| Previous / next page | Page Up / Page Down |
| Show/hide, lock/unlock | Ctrl + Shift + H / Ctrl + Shift + L |
| Flip horizontal / vertical | Shift + H / Shift + V |
| Rotate in 15° steps | Shift while rotating |
| Align left / h-center / right | Alt + A / Alt + H / Alt + D |
| Align top / v-center / bottom | Alt + W / Alt + V / Alt + S |
| Rulers / Outlines / Pixel grid | Shift + R / Ctrl + Y / Shift + ' |
| Snap to pixel grid | Ctrl + Shift + ' |
| Measure distances / skip snapping | Hold Alt / hold Ctrl while dragging |
| Find layers / Quick actions | Ctrl + F / Ctrl + K |
| Minimize UI / Hide UI | Shift + \\ / Ctrl + \\ |
| New tab / Close tab / Next tab | Ctrl + N / Ctrl + W / Ctrl + Tab |
| New / Open / Save / Save as | Ctrl + N / O / S / Shift + S |
| Export… | Ctrl + Shift + E |

## Project layout

```
scripts/model/      DesignNode (a layer), DesignPage (one page's layer tree), DesignDocument
                    (pages, image store, file format), Paint (fill and stroke paints,
                    gradient geometry, blend modes), ImagePaint (image fill geometry),
                    TextLayout (line wrapping, carets, mixed styles), TextStyles
                    (style ranges inside a text layer), FontLibrary (fonts),
                    PathGeometry (bezier math), PathBoolean (boolean
                    operations on bezier paths), ShapePaths (layers as paths)
scripts/export/     DesignExporter: export settings, SVG writer, PNG/JPG rasterizing;
                    PaintSvg: gradients and blend modes in SVG
scripts/editor/     AppState: selection, tools, undo/redo, clipboard, file state;
                    TextEditSession: editing a text layer on the canvas
assets/fonts/       Inter, bundled under the SIL Open Font License
scripts/ui/         CanvasView, PathTools (pen, pencil, point editing), PagesPanel, LayersPanel, AssetsPanel, PropertiesPanel, ComponentSection, EffectsSection, ExportSection, ExportDialog, NumberField, theme and icons
scripts/ui/effects_renderer.gd  Draws shadows and blurs through SubViewport shader passes
scripts/ui/canvas_content.gd    Splits the canvas into blend mode surfaces; PaintRenderer
                    draws paints and stroke bands; PaintSection, PaintPicker,
                    GradientBar, GradientHandles and BlendMenu are the paint UI
shaders/            The effect passes (spread, Gaussian blur, composite)
scripts/main.gd     Window layout, menus, shortcuts, dialogs
tests/run_tests.gd  Headless tests (model, undo, and a scripted UI session)
tests/component_tests.gd  Components and instances (model and UI)
tests/region_tests.gd     Masks, sections and slices (model, export and UI)
tools/screenshot.gd Renders the screenshot above
tools/effects_preview.gd Renders a sample of every effect
```

The model knows nothing about the UI. Every edit goes through `AppState` as one of four operations (insert layers, remove layers, set properties, reorder), each recorded in Godot's `UndoRedo`. The document's `nodes` and `background` always refer to the open page; layer edits are recorded through `AppState.on_page()` so undo and redo switch back to the page they belong to. Frames and groups fit the same scheme: a layer's container is just its `parent_id` property, layers keep absolute coordinates, and structural edits such as grouping are recorded as a diff of those four operations (`AppState.commit_structure`). Frames clip by intersecting outlines with `Geometry2D`. The small set of operations is the natural unit to sync for multiplayer.

Boolean groups are containers like groups (`parent_id`), with a `boolean_op`. `ShapePaths` turns any layer into exact bezier sub-paths, and `PathBoolean.combine()` flattens them into short edges that remember which bezier segment and parameter range they came from, splits edges where they cross, keeps the pieces where the operation's rule differs on either side, chains them into rings and rebuilds each run of pieces from one segment as an exact piece of that segment, so arcs survive. The result is cached on the boolean group until a descendant changes; edits applied in one batch (such as moving the group with its children) compute it once.

Components are frames with a `component_role`. An instance points at its main component (`component_id`), each layer inside it at the layer it copies (`source_id`), and `overrides` lists the properties a layer changed. `DesignDocument` rebuilds instances whenever something inside a main component changes; because that rebuild depends only on the main component and the overrides, it is never recorded for undo (undoing an edit to the main component simply syncs the instances back), and layers it creates get ids derived from their instance and source so redo recreates them with the same ids.

## Tests

```
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
```

The same commands run in GitHub Actions on every pull request.

Export writes every layer as SVG and rasterizes PNG and JPG from that SVG with Godot's built-in SVG renderer, so bitmap and vector output match and export works without a GPU (the tests run it headless). A new layer type exports by adding a branch to `DesignExporter.node_to_svg()` (or `_geometry()` for a closed shape) and, if it paints outside its box, to `render_bounds()`.

## Not built yet

Outline stroke, gradient or image fills on text, strokes on text, nested list levels, image adjustments (exposure, contrast and so on) and real-time collaboration.
