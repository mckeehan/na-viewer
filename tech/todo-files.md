# Todo files

## Which files

The list is na's own, `~/Library/Application Support/na/tdlist.txt`. Files that no longer exist are skipped. **File > New Todo File…**, or the button shown when there are none, makes one and adds it to this list; its extension is `ext` from `~/Library/Preferences/na/na.rc`, or `taskpaper`. They are sorted by name, ignoring case and folder. Badges on files count open `@na` items outside Archive.

## Edits

- Starting, pausing, finishing and adding write the same text as `na update --started`, `na update --untag started`, `na complete` and `na add`.
- An edit is refused if its line changed on disk since it was read.
- The previous contents go to na's backup folder first, so `na undo` works.
- Unchecking an item removes `@done`, `@started` and `@doing`, or undoes the finish exactly if that was the last change.
- A change to several items is one edit, and one undo.
- Undo and redo put back whole files, and only if they are byte for byte as the app left them. If one isn't, every change to that file is dropped from the history, so changes to other files can still be undone.
- The history holds the last 50 changes, including those made from a phone. It isn't kept after quitting.

## What is refused

- A note line that TaskPaper would read as a task or project.
- A project name with tags, because some of them hide the project from na; see [below](#the-project-reviews-section).

## Placement

- A new top-level project goes above Archive.
- Subtasks don't get `@na`.
- Actions can be moved only within their file.

## How files are shown

- Notes are left out of the list, except text that belongs to no item or that follows a subtask, which the details panel doesn't show. A search that matches a note lists its item.
- A top-level project named after its file is left out, unless it has tags, matched the search, or has items that would otherwise seem to belong to the project above.
- The circle is half filled for `@started` and `@doing`, checked for `@done`, crossed for `@cancelled`, paused for `@waiting`, `@hold` and `@blocked`, and dotted for `@maybe` and `@someday`.

## The Project Reviews section

Review dates and project status are kept in a `Project Reviews:` section, one line per project:

```text
Project Reviews:
	Home:Garden @review(every 2 weeks) @reviewed(2026-12-23)
	Trip to the Coast @onhold @deferuntil(2027-03-01)
```

They aren't tags on the project itself, because na 1.0.5 doesn't recognize a project whose line has a tag with a space in its value, such as `@review(every 2 weeks)`: it lists the project's actions under the one above. Tags without one, such as `@projecttype(sequential)`, are fine.

Renaming a project in the app updates its line. Renaming it elsewhere leaves the line behind.
