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

`na complete` knows nothing of `@repeat`, so the app offers to create the next item for those finished that way, or [does it itself](#finished-elsewhere).

## Project status

Status is kept in the [Project Reviews section](todo-files.md#the-project-reviews-section). `@hold`, `@waiting`, `@blocked`, `@maybe`, `@someday` and `@defer(date)` on a project's own line, as in an OmniFocus export, count too, and move there when the status is changed in the app.

na takes no notice of any of this, so `na next` still lists these actions.

## Next steps

Finishing or cancelling a project's last `@na` action suggests the next open one in the list, subtasks before the task they belong to, skipping those waiting, maybe or deferred. With `@projecttype(sequential)`, the finished action needn't have had `@na`. Nothing is suggested for items finished outside the app, but Review flags their project, and a sequential one can be [followed up](#finished-elsewhere).

A task with a `@projecttype` of its own counts as the project of its subtasks. When a sequential one repeats, only the first step of the next one keeps `@na`.

In files that never use `@na`, Review counts whatever can be done now.

### Opening an item from a script

A link shows an item in its project, selected and with its details:

```text
naviewer://item?file=/Users/me/Home.taskpaper&line=12&text=-%20Change%20the%20filter%20%40repeat(monthly)
```

`text` is the whole line without its indentation, and `line` its number counted from 0, to tell equal lines apart. Everything has to be percent-encoded, spaces as `%20`. If all the item's subtasks are finished, a bar offers to finish it too, which also makes the next one if it repeats. It is offered again if a step is added and finished later, until **Not Yet** is clicked. A link never changes a file by itself, as any web page can open one, and it only works for todo files `na` knows.

## Finished elsewhere

With `followsUp` on in the app's settings, `Elsewhere.swift` compares each file with how it was when last looked at, once it has been the same for five seconds. `FollowUp.swift` works out what to change.

- An item counts as finished when it was open before and isn't open now. It is known by its `@doing` id, or by its words. One that arrives already done isn't counted.
- What was finished in the app itself, or from a phone, is left out.
- A repeating item without its next occurrence is found even if it was finished while the app was closed.
- Each is added by itself only once. If undoing brings it back, the app offers instead. The last 500 are remembered.
- The file is changed only if it is still the version that was looked at, and the old one goes to na's backup folder first.
- The task that finished steps belong to isn't finished.

## Agenda

- Midnight counts as no time.
- Finished, cancelled and archived items, and those in projects on hold, are left out.
- The Doing section reads `doing on` in the home folder, for every section of the log. Today's is read again every minute while the window can be seen.

## Reminders

The next 60 are handed to macOS, as it limits how many an app can have waiting. Items due at the same moment share one.

## Apple Reminders

- `AppleReminders` reads and changes them through EventKit. `Reminders`, despite its name, is the notifications above.
- They are read again whenever EventKit says something changed. Nothing is kept by the app except which lists are hidden.
- Ticking off a repeating reminder doesn't finish it: Reminders moves it, and its alarm, to the next date and leaves a finished copy under a new identifier. Undo puts the dates back and removes that copy, found by its list, title and due date.
- A change of date moves the alarm set for the old one. Other alarms are left alone.
- Undoing a deletion makes a new reminder from what EventKit offers: fields, dates, alarms, repeat, address. It has a new identifier, so `renamed` leads earlier changes to it.
- Undo and redo share the history of the todo files. A change to a reminder has no files, unless it was moved to one. If the reminder was changed meanwhile, it is left alone and the change is forgotten.
- Moving one writes the todo file first, then ticks it off, and puts the file back if that fails. Undo first checks that the file is as it was left, so that neither half is undone alone.
- `Edit.noteLines(from:)` changes the lines of a note that TaskPaper would read as something else.
- EventKit doesn't offer tags, subtasks, sections or the order within a list.
