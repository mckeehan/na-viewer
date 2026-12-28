# Themes

TaskPaper stylesheets from `~/Library/Application Support/TaskPaper/StyleSheets` are listed automatically. Add Theme copies others to `~/Library/Application Support/NA Viewer/Themes`. Edited files are read again when you return to the app.

Used from a stylesheet:

- variables, arithmetic, color functions, nesting and attribute selectors
- `editor`: text, background, caret (the accent color) and selection colors, and font
- `sidebar`: background
- `item`, `run[content]`, `run[link]` and `run[tag]`: colors, plus font, weight, italics and strikethrough for item text

## Text size

The size chosen in Settings (`fontSize`, 14 unless changed) is a scale for the whole main window (`TextSize.swift`). A font size set in a stylesheet is multiplied by it. Side panels widen by half as much as the text, and never get narrower than usual. macOS doesn't scale its own pop-up menus, so at other sizes the app draws its own.

## Not used

Line height, handles, guide lines, mixins and `@import` are ignored.
