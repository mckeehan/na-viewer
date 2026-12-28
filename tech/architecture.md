# Architecture

| Target | What it is |
| --- | --- |
| `TaskPaperKit` | Everything about the format, without any interface: outlines, queries, dates, repeats, edits, reviews, na's saved searches, stylesheets |
| `NAWeb` | The web API's requests and answers, device keys, Markdown lists, and the page for phones in `Page/`, which is built into the program |
| `NAViewer` | The Mac app, in SwiftUI, and the web server |
| `JiraImport`, `jira-to-na` | The Jira importer, and its command |

The [zsh plugin](zsh.md) in `zsh/` isn't part of the Swift package, and works without the app.

## Where to look

- `Library` (`NAViewer/Library.swift`) holds the todo files. It looks for changes on disk every second, and all edits go through its `perform`. The built-in searches are in `Filters`, in the same file.
- `Outline` (`TaskPaperKit/Outline.swift`) is a parsed file; `Editor.swift` and `OutlineEdits.swift` make changes to one.
- `ActionView.builtin` (`NAViewer/ActionView.swift`) lists the views: a title, an icon, a color and a search.
- `Rail.swift` is the left panel, `ContentView.swift` the window, `DocumentView.swift` the list and `DetailsPanel.swift` the details.

## Where things are kept

| What | Where |
| --- | --- |
| Actions, projects, review dates, project status | The todo files |
| Settings, folds, paired devices | The app's preferences, `local.na-viewer` |
| Themes you added | `~/Library/Application Support/NA Viewer/Themes` |
| The list of todo files, saved searches, backups | na's folder, `~/Library/Application Support/na` |
