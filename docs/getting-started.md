# Getting started

## What you need

- A Mac with macOS 14 or later.
- Optional: [na](https://github.com/ttscoff/na), to work with the same todos in Terminal.
- Optional: [doing](https://github.com/ttscoff/doing), to log what you work on.

NA Viewer is built from its source, which takes Xcode or its command line tools. In the project's folder:

```bash
./scripts/build-app.sh
```

Then open `dist/NA Viewer.app`.

## Your first todo file

If you are new to `na`, NA Viewer opens with **No Todo Files**. Click **Create a Todo File…**, then choose a name and a folder. The file starts with an Inbox, and ⌘N adds your first action to it.

With `na` you can make one in Terminal instead. This makes a todo file named after the folder you are in, with one action:

```bash
na add "Buy milk @na"
```

## How many todo files?

Start with one in your home folder, for everything that has no better place. Add more when a part of your life or work deserves its own list. NA Viewer shows them all together, so splitting them up doesn't hide anything.

Two ways to split them work well:

- **One for each piece of work**, kept in its folder, such as `~/src/website/website.taskpaper`. In Terminal, `na` then shows what is next for the folder you are in. This suits code and anything else that has a folder of its own.
- **One for each area of responsibility**, such as Home, Health, Finances and Work. An area is something you look after for good, with no end date. The idea comes from the [PARA method](https://fortelabs.com/blog/para/).

You can mix them: a general file at home, one for each area, and one in the folder of each big piece of work.

Inside a file, a *project* is smaller: a heading such as `Repaint the hallway:` with its actions below it. If one outgrows its file, give it a file of its own.

To add a file, choose **File > New Todo File…**. Or go to its folder in Terminal and run `na add` with its first action, as above.

## Where your files come from

If you already use `na`, there is nothing to import. NA Viewer shows the todo files `na` already knows, and `na` learns of a file when you use it in that file's folder. If a file is missing, run `na next` in its folder.

The files stay plain text. Changes you make with `na`, TaskPaper or a text editor show up within about a second, and changes you make here are there for those too.

To try things out first, make some [sample files](samples.md).

## A quick look around

![A task list with an action's details](images/todos.png)

- The **left panel** switches between [Agenda](agenda.md), Todos, [your searches](lists.md), Tags and [Review](review.md). Badges count what each finds.
- The **sidebar**, in Todos, picks a file, a search or a tag.
- The **list** shows actions under their file and project.
- The **details panel** opens when you select something. Escape closes it.
- The **gear** at the bottom left opens Settings.

## Tags NA Viewer understands

Any tag works. These also change how an action looks or behaves:

| Tag | Meaning |
| --- | --- |
| `@na` | A next action |
| `@started`, `@doing` | In progress |
| `@done`, `@cancelled` | Finished, or dropped |
| `@waiting`, `@hold`, `@blocked` | Waiting |
| `@maybe`, `@someday` | Perhaps later |
| `@flagged`, `@today` | Stands out; is in Today |
| `@priority(1)` to `@priority(5)` | Priority, 5 being highest |
| `@due(date)`, `@defer(date)` | [When it is due, and when it can start](dates.md) |
| `@repeat(rule)` | [Comes back when finished](dates.md#repeats) |

You rarely need to type them: the details panel has a control for each.

### Contexts

A context says where you do something, or what you need for it. It is a tag you make up, such as `@phone`, `@errand` or `@desk`:

```
- Ask Robin about the spare key @na @phone
- Order seeds for spring @na @errand
```

[Agenda](agenda.md#tasks) can then group your tasks by context, so that all your phone calls are together, and **Tags** in the left panel lists everything with that tag.

An action has one context: its first tag that isn't a mark of status and has no value. So `@na @due(2026-05-01) @phone @desk` goes under **Phone**. The marks of status are `@na`, `@flagged`, `@today`, `@started`, `@doing`, `@done`, `@waiting`, `@hold`, `@blocked`, `@maybe`, `@someday` and `@cancelled`.

## Keyboard shortcuts

| Keys | |
| --- | --- |
| ⌘1, ⌘2, … | Go to an item in the left panel |
| ⌘N | New action |
| ⌥⌘N | New project |
| ⌘↩ or ⇧⌘N | Add an action below the selected one, or at the bottom of the selected project |
| ⇧⌘↩ | Add a subtask |
| ⌘F | Search |
| ⌥⌘↑, ⌥⌘↓ | Move the action up or down |
| ⌃⌘N | Accept the suggested next step |
| ⌘⌫ | Delete |
| ⌘[, ⌘] | Previous or next day, in Agenda |
| ⌘R | Mark reviewed, in Review |
| ⌘+, ⌘-, ⌘0 | Bigger, smaller or normal text |
| ⌘, | Settings |
| Escape | Close details |
