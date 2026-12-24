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
| Done | Everything finished |

Except in Deferred and Done, actions put off until later stay out until [their date](dates.md#putting-something-off).

## Your left panel

In **Settings > Left Panel**, check the searches you want as icons, and drag them into order. The others stay one click away under **More**. **Edit** changes a search's name, icon and color, and whether it hides deferred actions.

## Searching

Press ⌘F and type a word, or a search such as:

```text
@na and @errand
@due < tomorrow and not @done
project = "Garden"
@priority > 3
```

These are the searches [TaskPaper](https://www.taskpaper.com) uses, with a few additions: `@deferred` finds what is put off, and `@onhold` finds what is in projects on hold.

To keep a search with a file, add a line such as `Errands @search(@na and @errand)` to it. It appears in that file's sidebar.

## Searches saved in na

Searches you save with `na` appear in NA Viewer by themselves, under More:

```bash
na next --all --save errands errand
```

They cover all your todo files, whatever folder you saved them in. Give one the name of a built-in search, such as `today`, and it takes that search's place.

Some `na` options can't be shown here. Such a search is listed with the reason; [the details](../tech/searches.md) say which options work.

## Tags

**Tags** in the left panel lists every tag in all your files, with a count of unfinished items. Turn on **Include finished** to count and show the rest.
