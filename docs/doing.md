# Working with doing

[doing](https://github.com/ttscoff/doing) keeps a log of what you work on. If it is installed, NA Viewer fills it in as you start and finish actions.

## An example

Your file `Home.taskpaper` has the action "Compare train times".

1. At 1:10 PM, click its **play** button. The action is marked as started, and `doing` gets a new entry, as if you had typed:

   ```bash
   doing now "Compare train times @home"
   ```

   The `@home` tag comes from the name of the todo file, so you can tell later which file the work was for.
2. At 1:45 PM, click the **circle** to finish the action. The `doing` entry is finished too, so your log says you spent 35 minutes on it.

**Pausing** also finishes the entry. When you start the action again, it gets a new entry, so each stretch of work is logged. **Undo** takes back the change in both places.

While an action is started, and after you finish it, it has a `@doing(…)` tag with a code. That links it to its log entry, so leave it there. Pausing removes it.

## Seeing your log

- **An action's details** show the log entry from when you last started it. Entries from before a pause stay in your log, but aren't listed there.
- **[Agenda](agenda.md#doing)** shows everything you logged on a day, whether it came from NA Viewer or not.

## If you rotate your log

`doing rotate` keeps your log short by moving entries to dated files, such as `what_was_i_doing_2026-12-20.md`. NA Viewer looks in those too, so details and Agenda still show the older entries. Leave the files where `doing` puts them, beside your log.

Finish or pause what you are working on before you rotate. `doing` moves a running entry as well, and finishing the action later won't stop its clock.

## Settings per folder

If a todo file's folder has its own `.doingrc`, it is used for that file's actions.

## Turning it off

Turn off **Settings > General > Use doing** to leave your log alone. Starting and finishing then only change the todo file. Without `doing` installed, that is what happens anyway.
