# Reminders and calendars

All of these are off at first. macOS asks for permission when you turn one on.

## Reminders about your actions

Turn on **Settings > General > Remind me when something is due** to get a notification as each due date arrives. An action with a time is announced at that time. For those due on a day, choose the hour in Settings.

Click a notification to open the action.

Reminders arrive even when NA Viewer is closed. It only notices changes to your files while it is open, though, so open it now and then. It hands macOS the next 60 reminders at a time.

Finished actions, and those in projects on hold, send none.

## Apple Reminders

Keep some things in Apple's Reminders app? Turn on **Settings > Reminders > Show Apple Reminders** to see them here too, and uncheck the lists you don't want.

- **[Agenda](agenda.md)** shows those due that day, and on today what is overdue, with the name of their list.
- **Reminders** in the left panel shows everything still to be done, by list. The number on it is how many are due today or overdue.

- **Finish** one by clicking its circle. One that repeats moves to its next date.
- **Change** one by clicking it. The details panel has its title, date, priority, list and note.
- **Add** one with ⌘N while you are in Reminders. Elsewhere, choose a list under **Add to**, also in [quick capture](capture.md). Type the date in words, such as `tomorrow` or `friday 17:00`.
- **Delete** one with ⌘⌫, or from its details.
- **Move** one to a todo file with **Move to na…**, in its details or its right-click menu.

What you do here happens in Reminders, on all your devices. You can undo it, as with any [change](actions.md#deleting-and-undoing). A reminder you deleted comes back without the tags, subtasks and images it had in Reminders.

### Moving one to a todo file

Say you told Siri "remind me to call the plumber", and it belongs with the rest of your house project. Choose **Move to na…**, pick the file and project, and add any tags to its title. NA Viewer makes it an action there, and ticks off the reminder.

- Its due date, priority and note go along. High becomes `@priority(5)`, Medium 3 and Low 1.
- Tags, subtasks, images and alerts don't. They are still on the finished reminder in Reminders.
- If it repeats, only this one moves. The next one stays in Reminders.
- In a note, a line that starts with `-` gets a `•` instead, and one that ends with `:` loses the colon. `na` would otherwise take them for actions and projects.

One **Undo** removes the action and brings back the reminder.

### On your phone

Agenda in the [phone app](phone.md) shows the reminders due that day, and you can tick them off there. To add or change one, use the Reminders app.

### What stays in Reminders

Unless you move one, reminders stay in the Reminders app. They aren't copied to your todo files, so `na` and your searches don't find them. For tags, subtasks, images, and how one repeats, use the Reminders app; **Open Reminders** takes you there.

## Calendars

Turn on calendar events in **Settings > Calendars** to see them in [Agenda](agenda.md). Calendars are listed by account; uncheck the ones you don't want, one by one or a whole account at a time.

NA Viewer only reads your calendars. It never changes them.
