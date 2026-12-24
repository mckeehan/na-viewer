# Dates, repeats and projects

## Dates

Phrases are TaskPaper's, in English, with weeks starting on Monday (`DateParser.swift`). They are saved as `YYYY-MM-DD`, with a time if they have one. A phrase that starts with `+` or `-` counts from this moment, so `+3 days` has a time and `today +3 days` doesn't. A weekday typed for a due or defer date means the next one; in a search it is the one in the current week.

## Deferred items

An unfinished item is deferred while it, or a project or task it is in, has a `@defer` date still to come, or its project is on hold. Next Actions, In Progress, Today, Flagged and Not Done leave it out. An overdue item shows anyway, unless its project is on hold.

## Repeats

`@repeat(rule)` reads rules the way OmniFocus writes them, and short forms such as `weekly` and `2w` (`Repeat.swift`).

- The rule moves the due date, or the defer date when there is none, and passes over dates already gone by. The other date keeps its distance.
- An item with neither date gets a defer date, or it would be back at once.
- `after completion` counts from the day the item is finished.
- Day 31 stands for the last day of a shorter month.
- An item whose rule can't be read isn't finished.

`na complete` knows nothing of `@repeat`, so the app offers to create the next item for those finished that way.

## Project status

Status is kept in the [Project Reviews section](todo-files.md#the-project-reviews-section). `@hold`, `@waiting`, `@blocked`, `@maybe`, `@someday` and `@defer(date)` on a project's own line, as in an OmniFocus export, count too, and move there when the status is changed in the app.

na takes no notice of any of this, so `na next` still lists these actions.

## Next steps

Finishing or cancelling a project's last `@na` action suggests the next open one in the list, subtasks before the task they belong to, skipping those waiting, maybe or deferred. With `@projecttype(sequential)`, the finished action needn't have had `@na`. Nothing is suggested for items finished outside the app, but Review flags their project.

In files that never use `@na`, Review counts whatever can be done now.

## Agenda

- Midnight counts as no time.
- Finished, cancelled and archived items, and those in projects on hold, are left out.
- The Doing section reads `doing on` in the home folder, for every section of the log. Today's is read again every minute while the window can be seen.

## Reminders

The next 60 are handed to macOS, as it limits how many an app can have waiting. Items due at the same moment share one.
