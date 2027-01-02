# Working with actions

## Adding

Choose **Item > New Action** (⌘N), or click **+**. Choose the project, and whether the action goes at its top or bottom. It is tagged `@na`, so it is in Next Actions right away.

To add an Apple reminder instead, choose its list under **Add to**. This is there once you [show Apple Reminders](reminders-and-calendars.md#apple-reminders).

To add one without leaving another app, see [Quick capture](capture.md).

## Starting and finishing

- Click the **circle** to finish an action. Click it again to reopen it.
- Click the **play** button to start one, and **pause** to stop without finishing. A started action shows how long it has been going.
- Click the **flag** to flag it.

The circle shows where an action stands: open, half filled when started, checked, crossed out when cancelled, paused when waiting, or dotted for maybe. It turns red when the action is overdue, and orange when it is due today or flagged.

If you use `doing`, starting an action [logs it too](doing.md).

## Finishing somewhere else

You may finish an action in TaskPaper, with `na complete` or in a text editor. To have NA Viewer do the rest there too, turn on **Settings > General > Follow up on actions finished elsewhere**.

For example, you add `@done` to "Water the plants", which repeats every three days, and save the file. A few seconds later NA Viewer:

- adds the next "Water the plants", due in three days
- finishes its `doing` entry, if one is running

If the action was a step in a [sequential project](projects.md#changing-when-it-suggests), the next step gets `@na`, unless another one has it already.

A bar at the bottom says what was done, with **Undo**. If more than five actions in a file need this at once, as after restoring a file, the bar asks first.

Before you turn it on:

- **NA Viewer has to be running.** If it wasn't, it adds missed repeats when you open it, but not next steps, and `doing` entries keep running.
- **Save before you switch apps.** NA Viewer waits until a file has been left alone for five seconds, but it can't see changes another app hasn't saved yet. What TaskPaper does then hasn't been tested.
- **If several Macs share your files,** turn it on on one of them only, or an action could come back twice.

## Details

Select an action to see and change its title, status, priority, dates, project, tags and note. Titles, times and notes are saved when you click elsewhere. As you type a tag, NA Viewer suggests those you already use.

A small note symbol in the list means the action has a note. Click it to read it.

## Adding below

**Item > Add Action Below** (⌘↩ or ⇧⌘N) adds one right after the selected action, past its note and subtasks. With a project selected, it goes at the bottom of that project, above any projects inside it. The new action is then selected, so press ⌘↩ again to add the next.

It isn't tagged `@na` unless you type that, so it shows in Everything and Not Done, but not in Next Actions.

## Subtasks

**Item > Add Subtask** (⇧⌘↩) adds one under the selected action.

## Reordering and moving

Drag an action between two others, or onto a project to put it first there. Its note and subtasks come along. ⌥⌘↑ and ⌥⌘↓ do the same from the keyboard.

An action can't be moved to a different file, and projects can't be dragged.

## Several at once

Select more with ⌘-click, or a range with ⇧-click. The details panel then changes them all: status, flags, priority, dates, tags, project, or delete. Moving to another project works when they are in the same file. Actions are started one at a time.

## Deleting and undoing

⌘⌫ deletes the selected item with everything inside it, after asking.

After any change, a bar at the bottom of the list says what was done and offers **Undo**. It goes away after 15 seconds, but stays while the pointer is on it. To give yourself more or less time, use **Settings > General > Hide messages about changes**.

The bar being gone doesn't mean it's too late. **Edit > Undo** (⌘Z) takes back the last change, and choosing it again takes back the one before. **Edit > Redo** (⇧⌘Z) brings them back. This works for the last 50 changes, until you quit NA Viewer. While you type in a field, ⌘Z undoes your typing first.

Changing several actions at once counts as one change. `na undo` works too, for the last change to a file.

If a line was changed elsewhere in the meantime, NA Viewer tells you instead of overwriting it.
