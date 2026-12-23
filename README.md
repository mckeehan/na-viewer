# NA Viewer

A Mac viewer for the TaskPaper files that [na](https://github.com/ttscoff/na) keeps.

    ./scripts/build-app.sh   # builds dist/NA Viewer.app
    swift test

- The file list is na's own registry, `~/Library/Application Support/na/tdlist.txt`. Deleted files are skipped. Badges count open `@na` items outside Archive.
- Changes on disk show up within about a second.
- Searches come from `Title @search(query)` lines in the file. The query syntax is TaskPaper 3's; `Sources/TaskPaperKit/Query.swift` lists the deliberate differences.
- Start, Pause, Finish and New Action write the same text as `na update --started`, `na update --untag started`, `na complete` and `na add`. An edit is refused if its line changed on disk, and the previous contents go to na's backup folder first so `na undo` works.
- Start also starts a [doing](https://github.com/ttscoff/doing) entry, linked the way na's StartDoing plugin does it: `@doing(id)` on the action, `na:id` in the entry's note. Finish and Pause finish that entry, and Undo reverses it. Commands run in the todo file's folder, so its `.doingrc` applies. Without `doing` installed, only the todo file changes. `DOING_BIN` overrides its location.
- The circle beside a task is open, half filled (`@started`, `@doing`), checked (`@done`), crossed (`@cancelled`), paused (`@waiting`, `@hold`, `@blocked`) or dotted (`@maybe`, `@someday`). Clicking it finishes the task. Unchecking removes `@done`, `@started` and `@doing`, or undoes the finish exactly if that was the last change.
- The icon rail on the far left holds Todos, the views that gather actions from every file, and Tags (⌘1, ⌘2, …). Views are the values in `ActionView.all` (`Sources/NAViewer/ActionView.swift`): a title, an icon, a color and a search.
- Tags lists every tag across the files and counts unfinished items; Include finished adds done and cancelled ones.
- Selecting an item opens its details: title, status, start and finish times, project, tags, note, links and, for items with `@doing(id)`, the matching `doing` log entries (`doing search`, run in the todo file's folder). Title, times and note save on leaving the field; Return also saves all but the note. Tags complete from the names and values already in use. A note line that TaskPaper would read as a task or project is refused.
- Tasks show their tags on a second line. `@priority(1–5, 5 highest)`, `@due(date)`, `@defer(date)`, `@flagged` and `@today` get symbols, relative dates and controls in the details panel. Overdue items have a red circle; items due today or flagged an orange one. Items deferred to a later date are dimmed but still listed. Dates typed in words are saved as `YYYY-MM-DD`.
- Files, projects and subprojects fold in every view, with a count of what they hide. Folds are kept between launches, separately for Todos, Tags and each view. Under a file's name, a top-level project of the same name is left out unless it has tags, matched the search, or has items that would seem to belong to the project above.
