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
