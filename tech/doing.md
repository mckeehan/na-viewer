# doing

Starting an action also starts a [doing](https://github.com/ttscoff/doing) entry, linked the way na's StartDoing plugin does it: `@doing(id)` on the action, and `na:id` in the entry's note. Finishing and pausing finish that entry, and undo reverses it. Redo makes the entry run again, or finishes it at the original time.

- Commands run in the todo file's folder, so its `.doingrc` applies.
- The details panel finds an action's entries with `doing search`, run in the same folder.
- Entries moved by `doing rotate` are found too, for the details panel and Agenda. The dated files beside the log are scanned for the id or the day, and `doing --doing_file` reads only those that have it. `doing config get doing_file` says where the log is. The answer is kept, also between launches, and asked for again in the background after ten minutes.
- Agenda's Doing section and the phone page read the log file themselves, because `doing` takes most of a second just to start. The rules are those of `doing on`, and `doing` is asked only when the file can't be read. Changes that a `doing` plugin makes while reading don't show there. For today only the current log is read, unless it was rotated today.
- Rotated files are only read. `doing rotate` moves running entries too, and finishing an action doesn't finish one of those.
- `DOING_BIN` in the environment overrides where `doing` is, as in the na plugins.
- Without `doing`, or with it turned off, only the todo file changes.
