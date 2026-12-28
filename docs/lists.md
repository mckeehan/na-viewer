# Lists and searches

## Todos

Todos is the place to browse. Choose one file or All Files at the top of the sidebar, then a project, a search or a tag. **Everything** shows the whole file.

Click the arrow beside a file or project to fold it. A folded one shows how many items it hides, and each list remembers its own folds.

## The built-in searches

| Search | Shows |
| --- | --- |
| Next Actions | Unfinished actions tagged `@na`, outside Archive |
| In Progress | What you have started |
| Today | Tagged `@today`, due today, or overdue |
| Flagged | Flagged and unfinished |
| Deferred | Put off until later, or in a project on hold |
| Not Done | Everything unfinished |
| Done | Everything finished, outside [Archive](#archive) |

Except in Deferred and Done, actions put off until later stay out until [their date](dates.md#putting-something-off).

## Archive

The project `Archive`, where `na` moves finished actions, is hidden. Its actions stay out of every list, search and count, Done included.

To include them, click **Archive** at the right of the search field, or choose **View > Show Archive**. This applies to all lists, and stays on until you click it again. When everything a list would show is in Archive, the list says so.

A search that names the project, such as `project = "Archive"`, finds what is in it either way.

## Your left panel

In **Settings > Left Panel**, check the searches you want as icons, and drag them into order. The others stay one click away under **More**. **Edit** changes a search's name, icon and color, and whether it hides deferred actions.

## Searching

Press ⌘F and type a word to find every item that contains it. `errand` finds "Run errands with Robin" as well as everything tagged `@errand`.

To be more exact, search by tag, date or project:

| Search | Finds |
| --- | --- |
| `@errand` | Everything tagged `@errand`, finished or not |
| `@na and @errand and not @done` | Unfinished next actions tagged `@errand` |
| `@due < tomorrow and not @done` | What is due today or overdue |
| `@due <= today +7 days and not @done` | What is due in the coming week, or overdue |
| `project = "Garden"` | Everything in the Garden project, and in projects inside it |
| `@priority > 3` | Priority 4 and 5 |
| `@deferred` | What is [put off until later](dates.md#putting-something-off) |
| `@onhold` | What is in [projects on hold](projects.md#later-and-on-hold) |

Join parts with `and` or `or`, and put `not` before one to leave it out. A search doesn't skip finished actions by itself, so add `and not @done` when you only want what is left.

These are the searches [TaskPaper](https://www.taskpaper.com) uses, so ones you know from there work here. `@deferred` and `@onhold` are NA Viewer's own.

### Keeping a search with a file

If you use a search with one file only, you can store it in that file. Open the file in a text editor, and add a line with a name and the search:

```text
Errands @search(@na and @errand and not @done)
```

In NA Viewer, choose that file at the top of the sidebar. **Errands** is now listed under **Searches**, and shows matches from that file. TaskPaper lists it too.

For a search that covers all your files, save it with `na` instead, as follows.

## Searches saved in na

Searches you save with `na` appear in NA Viewer by themselves, under **More**.

For example, this saves a search called `errands` that looks for next actions tagged `@errand`, in all your todo files:

```bash
na next --all --save errands --tagged errand
```

**Errands** is then listed under **More**. Select it to see every unfinished next action tagged `@errand`, just as if you ran the saved search with `na`:

```bash
na saved run errands
```

To keep it in the left panel, check it in **Settings > Left Panel**.

### Replacing a built-in search

If you save a search under the name of a built-in one, such as `today`, yours replaces it. For a name with a space, use an underscore: `in_progress` replaces In Progress.

### Searches that can't be shown

NA Viewer always looks in all your todo files, even if you saved a search without `--all`. It can't use every `na` option, so a search with one it doesn't know is listed with the reason. [The technical notes](../tech/searches.md#searches-saved-with-na) say which options work.

## Tags

**Tags** in the left panel lists every tag in all your files, with a count of unfinished items. Turn on **Include finished** to count and show the rest.
