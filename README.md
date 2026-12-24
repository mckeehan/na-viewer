# NA Viewer

A Mac viewer for the TaskPaper files that [na](https://github.com/ttscoff/na) keeps.

    ./scripts/build-app.sh   # builds dist/NA Viewer.app
    swift test

The build is signed with your Apple Development certificate if you have one, so that macOS remembers permissions such as calendar access between builds. `SIGN_IDENTITY` picks another; `-` signs without one.

- The file list is na's own registry, `~/Library/Application Support/na/tdlist.txt`. Deleted files are skipped. Badges count open `@na` items outside Archive.
- Changes on disk show up within about a second.
- Searches come from `Title @search(query)` lines in the file. The query syntax is TaskPaper 3's; `Sources/TaskPaperKit/Query.swift` lists the deliberate differences.
- Start, Pause, Finish and New Action write the same text as `na update --started`, `na update --untag started`, `na complete` and `na add`. An edit is refused if its line changed on disk, and the previous contents go to na's backup folder first so `na undo` works.
- Start also starts a [doing](https://github.com/ttscoff/doing) entry, linked the way na's StartDoing plugin does it: `@doing(id)` on the action, `na:id` in the entry's note. Finish and Pause finish that entry, and Undo reverses it. Commands run in the todo file's folder, so its `.doingrc` applies. Without `doing` installed, only the todo file changes. `DOING_BIN` overrides its location.
- The circle beside a task is open, half filled (`@started`, `@doing`), checked (`@done`), crossed (`@cancelled`), paused (`@waiting`, `@hold`, `@blocked`) or dotted (`@maybe`, `@someday`). Clicking it finishes the task. Unchecking removes `@done`, `@started` and `@doing`, or undoes the finish exactly if that was the last change.
- The icon rail on the far left holds Todos, the views that gather actions from every file, and Tags (⌘1, ⌘2, …). Views are the values in `ActionView.builtin` (`Sources/NAViewer/ActionView.swift`): a title, an icon, a color and a search.
- Tags lists every tag across the files and counts unfinished items; Include finished adds done and cancelled ones.
- Agenda, first in the rail, shows one day: today, until you choose another with Yesterday, Today and Tomorrow, the arrows (⌘[, ⌘]) or the calendar button. Leaving it returns to today. It has three sections, each of which folds up under its title:
  - **Agenda**: items due that day, items whose `@defer` date arrives and, once turned on, events from the Mac's calendars, with those for the whole day beside those with a time. Today also has what is past due and what is tagged `@today`. Finished, cancelled and archived items are left out. Midnight counts as no time. Folded, it shows the next event or due item with a time still to come. + adds an action due that day.
  - **Doing**: what `doing` logged that day, from every section, read with `doing on` in your home folder. Today's is read again every minute while the window can be seen. It isn't there when Use doing is off.
  - **Tasks**: what a search of your choice finds, whichever day is shown. It starts with na's saved search `available`, or Next Actions if there is none.
- A web app for phones, off until you turn it on in Settings > Phone, shows the same lists, files and projects, Today, Forecast and search, and adds, finishes and edits actions. See [Phone](#phone).
- Quick capture: choose a shortcut in Settings > Capture, and it opens a small window over any app to add an action. Return adds it, Escape closes the window and keeps what you typed. Settings also picks the file whose Inbox captured actions go to. With a shortcut set, closing the main window doesn't quit the app. An iPhone Shortcut can add actions too; see [Phone](#phone).
- Reminders, when turned on in Settings, are Mac notifications for unfinished items as their `@due` date arrives: at its time, or at an hour you choose for items due on a day. Items due at the same moment share one. Clicking it opens Today, and the item's details. The next 60 are handed to macOS, which shows them even while the app is closed; changes made to the files meanwhile are picked up the next time it is open.
- Review lists the projects that have open actions directly in them, each due for a look every week unless you choose otherwise, for all in Settings or for one in Review or its details. Each says how many next actions it has; one with things to do but nothing tagged `@na` is flagged (in files that never use `@na`, whatever can be done now counts). Mark Reviewed (⌘R) records today and moves on. Archive and finished projects are left out.
- Review dates are kept in the todo file, in a `Project Reviews:` section with one line per project, such as `Home:Garden @review(every 2 weeks) @reviewed(2026-12-23)`. They aren't tags on the project itself because na doesn't recognize a project whose line has tags. Renaming a project here keeps its dates; renaming it elsewhere makes it due again.
- Selecting an item opens its details: title, status, start and finish times, project, tags, note, links and, for items with `@doing(id)`, the matching `doing` log entries (`doing search`, run in the todo file's folder). Title, times and note save on leaving the field; Return also saves all but the note. Tags complete from the names and values already in use. A note line that TaskPaper would read as a task or project is refused.
- The list leaves notes out and marks items that have one with a note symbol; click it to read the note in the details panel. A search that matches a note lists its item. Text that belongs to no item, or that follows a subtask, stays in the list because the details panel doesn't show it.
- Finishing or cancelling a project's last `@na` action offers to make the following one the next action (⇧⌘N): the next open one in the list, subtasks before the task they belong to, skipping those waiting or maybe. A project tagged `@projecttype(sequential)`, as in an OmniFocus export, gets the offer even when the finished action had no `@na`; `parallel` and `singleaction` ones never do. Nothing is offered for items finished outside the app, but Review flags their project.
- Select several tasks with ⌘-click or ⇧-click, in one file or many, and the details panel changes them together: status, `@na`, `@flagged`, `@today`, priority, dates, tags, project (within one file) or deletion. All of it is one change to undo. Tasks are still started one at a time.
- Item > New Project (⌥⌘N), Add Subtask (⇧⌘↩) and Delete (⌘⌫) are also in the context menus and the details panel. Deleting takes everything inside along, asks first, and can be undone. Subtasks don't get `@na`. A new top-level project goes above Archive. Names with tags are refused, because na wouldn't recognize the project.
- Drag an action to reorder it, with its note and subtasks: between two others, or onto a project to put it first there. Item > Move Up and Move Down (⌥⌘↑, ⌥⌘↓) move the selected action past its neighbor in the list. Projects can't be moved, nor actions to another file.
- Tasks show their tags on a second line. `@priority(1–5, 5 highest)`, `@due(date)`, `@defer(date)`, `@flagged` and `@today` get symbols, relative dates and controls in the details panel. Overdue items have a red circle; items due today or flagged an orange one. Items deferred to a later date are dimmed but still listed. Dates typed in words are saved as `YYYY-MM-DD`.
- An item with a `@defer(date)` still to come, or inside a project or task with one, is left out of Next Actions, In Progress, Today, Flagged and Not Done until then. Deferred lists them all; Everything and Tags still show them, dimmed. An overdue item always shows. In a search of your own, `@deferred` finds them; na itself doesn't know that word.
- A whole project can be put on hold or deferred to a date, in its details, by right-clicking it, or (on hold) in Review. Its actions, and those of projects inside it, wait in Deferred meanwhile. A project on hold sends no reminders and isn't in Agenda, even for overdue items; in a deferred one, overdue items still show. It keeps coming up for review. In a search of your own, `@onhold` finds what is in projects on hold.
- Project status is kept with the review dates, as in `Home:Garden @onhold @deferuntil(2027-03-01)`. `@hold`, `@waiting`, `@blocked`, `@maybe`, `@someday` and `@defer(date)` on a project's own line, as in an OmniFocus export, count too, and move there when you change the status here. na itself takes no notice, so `na next` still lists these actions.
- Finishing an item with `@repeat(rule)` leaves its next occurrence below it, with its note and subtasks. The rule moves the due date, or the defer date when there is none, and passes over dates already gone by; the other date keeps its distance. Rules read like OmniFocus's: `every month`, `every 2 weeks`, `every weekday`, `every week on monday and thursday`, `every month on day 16`, `every month on the last day`. Add `after completion` to count from the day you finish. An item whose rule can't be read isn't finished. `na complete` knows nothing of `@repeat`, so the app offers to create the next one for items finished that way. Cancelling an item doesn't repeat it.
- Files, projects and subprojects fold in every view, with a count of what they hide. Folds are kept between launches, separately for Todos, Tags and each view. Under a file's name, a top-level project of the same name is left out unless it has tags, matched the search, or has items that would seem to belong to the project above.

## Settings

Open them with ⌘, or the gear at the bottom left.

- **Use doing**: turn off to leave your `doing` log alone. Starting, pausing and finishing then only change the todo file.
- **Remind me when something is due**: off at first. macOS asks for permission when you turn it on.
- **Calendars**: shows calendar events in Agenda; off at first. macOS asks for permission when you turn it on. Calendars are listed by account, and can be hidden one by one or an account at a time. Events are only read.
- **Review projects**: how often projects without a schedule of their own come up for review, or only those that have one.
- **Left Panel**: choose which searches are icons in the left panel, with their names, icons, colors and order. Edit also sets whether a search hides deferred items. The others are under More.
- **Themes**: System, Light, Dark and a few built-in color themes, plus your own. TaskPaper stylesheets (`.less`) work as they are. Those in `~/Library/Application Support/TaskPaper/StyleSheets` are listed automatically; Add Theme copies others to `~/Library/Application Support/NA Viewer/Themes`. Edited files are read again when you return to the app.

A theme can be as short as this:

```less
@text-color: #e8e0d0;
@background-color: #18141e;
@tint-color: orange;
item[data-type="project"] { color: hotpink; }
run[tag="data-errand"] { color: black; background-color: greenyellow; }
```

Used from a stylesheet: variables, arithmetic, color functions, nesting and attribute selectors; `editor` text, background, caret (accent) and selection colors and font; `sidebar` background; and for `item`, `run[content]`, `run[link]` and `run[tag]`, colors, plus font, weight, italics and strikethrough for item text. Line height, handles, guide lines, mixins and `@import` are ignored.

## Searches saved in na

Searches saved with `na next --save` appear under More by themselves, read from `~/Library/Application Support/na/searches`. Their commands are never run: the app translates them, so they stay live and cover every todo file, whatever folder or depth they were saved with. Results match `na saved run`, except that cancelled items are left out unless the search has `--done` or mentions them, and dates such as `due<today` are compared as dates.

One saved under a built-in search's name, such as `today` or `in_progress`, takes its place.

na compares dates as text, so `@due < tomorrow` finds every due date there. Let the shell work out the day instead, which the app reads too: `@due < $(date -v+1d +%F)`. To save that, write the search's file by hand, as `--save` would store today's answer.

Supported: a filter, `--search` (with `--exact`, `--regex` and `--no-search-notes`), `--tagged`, `--priority`, `--project`, `--tag` and `--done`. A search using something else, such as `--in`, `--file` or `--first-available`, is listed with the reason it can't be shown.

## Phone

Turn on **Let paired devices use NA Viewer** in Settings > Phone. The page is then at `http://localhost:8470`; reaching it from a phone is up to you.

- **This Mac only** suits a tunnel or proxy running on this Mac. **Any device that can reach it** listens on every network the Mac is on. NA Viewer doesn't encrypt connections itself, so the way in should.
- Every answer tells proxies such as Cloudflare not to store or rewrite it. A cache rule there that overrides these headers would still win, so leave this address out of any.
- On the phone, open the page, add it to the Home Screen, open it from there, then choose Pair a Device on the Mac and type the code. A code works once, for five minutes. The Mac keeps only a hash of each device's key; Remove shuts a device out at once.
- Without a key, nothing but the empty page is served. With one, only the todo files na knows can be read or changed.
- NA Viewer has to be running and the Mac awake. While this is on, closing the window doesn't quit the app.
- An item that changed on the Mac since the phone loaded it isn't overwritten; the phone says so and shows it as it is now.
- Lists that aren't in the Mac's left panel are under More. Without a connection, the phone shows the lists as they last were, and keeps what you add until the app is open and the Mac answers. Changing or finishing an item needs the Mac. Opening the app itself offline needs an `https` address.
- That copy stays on the phone, unencrypted by NA Viewer. Removing the device erases it the next time the phone reaches the Mac.
- More > Set Up an iPhone Shortcut, in the phone app, gives the steps for a Shortcut that adds what you type or say, without opening the app. It uses a key that can only add actions. Making another, or removing the phone, ends it. The Shortcut needs the Mac; it doesn't keep actions for later.

### API

Send `Authorization: Bearer <key>`, and JSON as `Content-Type: application/json`. Errors come back as `{"error": "…"}`.

| Request | |
| --- | --- |
| `POST /api/pair` | `{code, name}` gives `{key}`. The only one that needs no key. With `"only": "read"` the key can't change anything. |
| `GET /api/home` | The lists, files and projects, with counts. |
| `GET /api/list` | Items, by `view`, `file`, `project` (with `file`) and `q`, a search. |
| `GET /api/forecast` | What is past due, and the next 28 days. |
| `GET /api/markdown` | A list as Markdown; see [below](#markdown). |
| `GET /api/everything` | All of the above at once, for a copy to use offline. |
| `POST /api/add` | `{file, text}`, and optionally `project` (`Home:Garden`, else the Inbox), `due`, `isToday`, `isFlagged`, and an `id` of your own: sending the same one again adds nothing. |
| `POST /api/capture` | The same, with only `text` needed; without `file` it goes where Settings > Capture says. Answers in plain words, also when something is wrong. The only request a Shortcut's key can make. |
| `POST /api/shortcut` | `{}` gives a `{key}` for a Shortcut, and the `file` it adds to. |
| `POST /api/change` | `{file, line, text}` as the item was given, and one of `title`, `note`, `state`, `due`, `defer`, `priority`, `isFlagged`, `isToday`, `isNext`, `project`, `subtask`. |
| `POST /api/undo` | `{change}`, the id an addition or change gave, while it is the latest. |

### Markdown

`GET /api/markdown` gives a list as a Markdown checklist, to fetch from another computer. To set one up, choose Settings > Phone > Pair a Device on the Mac, then run this on the other computer with the code and your address. It keeps a key that can only read in `~/.na-viewer`:

    (umask 077; curl -s https://na.example.com/api/pair -H 'Content-Type: application/json' -d '{"code": "ABCD EFGH", "name": "Laptop", "only": "read"}' | sed 's/.*"key":"\([^"]*\)".*/header = "Authorization: Bearer \1"/' > ~/.na-viewer)

After that:

    curl -sK ~/.na-viewer https://na.example.com/api/markdown

- It is na's saved search `available`, or Next Actions if there is none. `?view=work` picks another list, by its name in na or in the app.
- Actions are grouped by context, their first tag without a value, such as `@office`; `@na`, `@flagged` and other marks of status don't count, and those without one go under Other. In each group, what is due soonest comes first, then the rest by name. `?by=project` gives headings by file and project instead.
- The marks are `[ ]`, `[/]` for flagged or started, `[?]` for waiting, `[x]` for done and `[-]` for cancelled.
- Jira keys become links when any todo file has a link to an item of the same Jira project.

## Jira

`jira-to-na` is a separate command that copies the Jira items a search finds into a todo file.

    ./scripts/build-jira-to-na.sh    # builds dist/jira-to-na
    dist/jira-to-na --preview        # shows what would change, and writes nothing
    dist/jira-to-na

It reads Jira through Atlassian's [acli](https://developer.atlassian.com/cloud/acli/), so sign in once with `acli jira auth login`; no token is kept here. Settings are in `~/.config/jira-to-na/config.json5`, or the file given with `--config`:

```json5
{
  file: '~/work/jira.na-taskpaper',         // required; its folder has to exist
  site: 'https://example.atlassian.net',    // required, for links
  jql: 'assignee = currentUser() AND statusCategory != Done',  // required
  project: 'JIRA Tasks',                    // where new items go
  tags: ['na'],                             // given to new items
  statusTags: { 'In Progress': ['flagged'], 'Blocked': ['waiting'] },
  // acli: '/path/to/acli',                 // if it isn't found by itself
}
```

- Each item becomes `- GD-1 Its summary @na @jira(In Progress)`, with its link as a note. The `@jira` tag marks what the import looks after; other items in the file are never changed, nor is anything in Archive.
- An item the search no longer finds is finished with `@done`. One that comes back, or that you finished while Jira still lists it, is reopened. Mark an item `@cancelled` to keep it off the list.
- The words follow Jira's summary. Notes, tags and the project you move an item to are kept. `statusTags` are added and removed only when the status in Jira changes.
- If Jira can't be read, nothing is written. `doing` entries aren't finished along with an item; the output says so when one may be running.
- To run it every hour, have launchd start `dist/jira-to-na` with a `StartInterval` of 3600, from a property list in `~/Library/LaunchAgents`.
