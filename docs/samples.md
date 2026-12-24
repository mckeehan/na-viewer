# Learn with sample files

Two made-up todo files, Home and Work, show what NA Viewer can do without touching your own lists. They are the ones in the pictures in these guides. Their dates are set around the day you make them, so there is always something due today and something overdue.

## Getting them

In NA Viewer's folder, run:

```bash
./scripts/make-samples.sh
```

This makes the folder `na-samples` in your home folder. Then let `na` find the files, and they appear in NA Viewer beside your own:

```bash
cd ~/na-samples && na next
```

If you changed the extension `na` uses, add the folder and your extension to the first command, for example `./scripts/make-samples.sh ~/na-samples na-taskpaper`.

## Things to try

**Plan your day.** Open [Agenda](agenda.md). "Replace the smoke detector battery" is overdue, and "Pay the water bill" is due at 5 PM.

**Finish something that repeats.** Finish "Pay the water bill". It comes back, due a month later, with its note. See [Repeats](dates.md#repeats).

**Follow a project step by step.** Finish "Compare train times" in Trip to the Coast. NA Viewer suggests "Reserve the cottage". Then finish "Fix the broken contact form" in Website: that project is tagged `parallel`, so nothing is suggested. See [The next step](projects.md#the-next-step).

**Find what is out of sight.** Choose **Deferred** in Todos. It has:

- "Prune the apple tree", which waits for a date
- the actions in Learn to Bake Bread, a project on hold
- those in Office Move, a project deferred for 30 days

Select one of those projects under **Everything** to see its status, and make it active again. See [Later and on hold](projects.md#later-and-on-hold).

**Review your projects.** Open [Review](review.md). Tidy the Shared Folder is marked **No next action**. House isn't due yet, as it has its own schedule of every two weeks.

**Use a search kept in a file.** Choose Home at the top of the sidebar, then **Errands**. See [Keeping a search with a file](lists.md#keeping-a-search-with-a-file).

**Save a search with na.** This makes one that covers both files, and yours. It appears under **More**:

```bash
na next --all --save errands --tagged errand
```

**Look inside.** Open the files in a text editor or TaskPaper to see how all this is written. **Project Reviews**, at the end of each, is where NA Viewer keeps holds, deferrals and review dates.

The samples have no calendar events or `doing` entries. If you use `doing`, starting an action in them adds a real entry to your log.

## Removing them

Delete the `na-samples` folder. NA Viewer and `na` both skip files that are gone. If you saved the `errands` search above, delete `errands.txt` from `~/Library/Application Support/na/searches`.
