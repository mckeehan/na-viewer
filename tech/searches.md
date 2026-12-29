# Searches

## Query syntax

The syntax is TaskPaper 3's: predicates, `/` paths, axes, slices and set operations (`Query.swift`). There are deliberate differences, so that filters written for na give useful results:

- `project = "X"` matches everything inside project X.
- `<`, `>` and `=` compare as numbers when both sides are numbers, so `@priority > 3` finds 10.
- They compare as dates when both sides are dates, so `@due < today` works without `[d]`.
- `@deferred` and `@onhold` find items put off until later, and those in a project on hold. na doesn't know these.

Lists leave out what is in a project named `Archive`, at any depth, unless **Show Archive** is on (`showsArchive` in the app's settings) or the search has a condition on that project (`Archive.swift`).

A file's own searches are its `Title @search(query)` lines.

## Searches saved with na

These are read from `~/Library/Application Support/na/searches`. **Their commands are never run**: `NaSearch.swift` translates them, so they stay live and cover every todo file, whatever folder or depth they were saved with.

Results match `na saved run`, except that Archive is hidden unless it is switched on, and cancelled items are left out unless the search has `--done` or mentions them, and dates such as `due<today` are compared as dates.

Supported: a filter, `--search` (with `--exact`, `--regex` and `--no-search-notes`), `--tagged`, `--priority`, `--project`, `--tag` and `--done`. A search using something else, such as `--in`, `--file` or `--first-available`, is listed with the reason it can't be shown.

One saved under a built-in search's name, such as `today` or `in_progress`, takes its place.

### Dates in na's searches

na compares dates as text, so `@due < tomorrow` finds every due date there. Let the shell work out the day instead, which the app reads too:

```text
@due < $(date -v+1d +%F)
```

To save that, write the search's file by hand, as `--save` would store today's answer.

## Speed

The left panel counts every search it shows, and More the rest, all while drawing the window. So:

- Dates are read by hand, not with a regular expression, and a search reads each one once.
- Counts are kept until a file or the minute changes.
