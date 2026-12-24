# doing

Starting an action also starts a [doing](https://github.com/ttscoff/doing) entry, linked the way na's StartDoing plugin does it: `@doing(id)` on the action, and `na:id` in the entry's note. Finishing and pausing finish that entry, and undo reverses it.

- Commands run in the todo file's folder, so its `.doingrc` applies.
- The details panel finds an action's entries with `doing search`, run in the same folder.
- `DOING_BIN` in the environment overrides where `doing` is, as in the na plugins.
- Without `doing`, or with it turned off, only the todo file changes.
