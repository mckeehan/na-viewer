# NA Viewer

A Mac app for the todo files you keep with [na](https://github.com/ttscoff/na).

`na` keeps next actions in plain TaskPaper files, one beside each project. NA Viewer gathers them all in one window, where you can see what's next, plan your day and change things. `na` keeps working just as before.

New to this? Start with one todo file in your home folder, and [add more as you need them](docs/getting-started.md#how-many-todo-files).

![Agenda shows a day's events, log and tasks](docs/images/agenda.png)

## Why use it

- **Your tasks are text files on your Mac.** They're TaskPaper files, with no account and no cloud service. Any text editor can open them, and they're still yours if you stop using the app.
- **It does what I missed from OmniFocus.** Deferred actions, sequential projects, repeats and project reviews, which I couldn't find elsewhere for plain text files.
- **Tasks stay beside the work.** Each project folder can have its own file, and you see them all in one window.
- **Your day is on one page.** Calendar events, Apple Reminders, due actions and tasks, side by side.
- **It can log your time.** If you use [doing](https://brettterpstra.com/projects/doing/), starting an action starts an entry there.
- **It goes with you.** Your Mac serves a web app for your phone and iPad, which also works offline.
- **It's free and open source.**

## Features

- **[Agenda](docs/agenda.md)**: a day's events, due actions, log and tasks on one page
- **[Lists and searches](docs/lists.md)**: next actions, tags and your saved `na` searches, across every file
- **[Editing](docs/actions.md)**: add, start, finish, reorder and change actions, one or many at once
- **[Dates and repeats](docs/dates.md)**: due dates, actions hidden until you can start them, and ones that come back
- **[Projects](docs/projects.md)** and **[review](docs/review.md)**: next steps, projects on hold, and a regular look at each
- **[Quick capture](docs/capture.md)** and **[reminders](docs/reminders-and-calendars.md)**
- **[Time log](docs/doing.md)**: starting an action starts an entry in [doing](https://github.com/ttscoff/doing)
- **[Phone and iPad](docs/phone.md)**: a web app that also works offline
- **[Markdown](docs/markdown.md)** and **[Jira](docs/jira.md)**: fetch lists from another computer, and import your Jira items
- **[zsh plugin](docs/zsh.md)**: shortcuts for `na` in your terminal, with or without the app
- **[Themes](docs/themes.md)**: built in, your own, or TaskPaper's, with text as large as you like

![A task list with an action's details](docs/images/todos.png)

## Get started

You need macOS 14 or later, and Xcode or its command line tools. `na` and `doing` are optional: without `na`, the app can create your first todo file.

```bash
./scripts/build-app.sh
open "dist/NA Viewer.app"
```

Then see [Getting started](docs/getting-started.md), or try it with [sample files](docs/samples.md).

## Documentation

- [docs](docs/README.md): how to use each feature
- [tech](tech/README.md): how it works, building, and the web API

## License

[MIT](LICENSE)
