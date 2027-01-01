# na in your shell

This is a zsh plugin with shortcuts for [na](https://github.com/ttscoff/na): see what you can do next, find actions, and start and finish them without typing long searches. It works with or without the NA Viewer app.

## An example

```text
$ na
[Home] :1  Paint the fence
[Trip] :5  Book train

$ na-start 1
$ na-finish 1
```

`na` lists your next actions, each with a number. `na-start 1` marks the first one as started, and `na-finish 1` marks it done. If you have [doing](https://github.com/ttscoff/doing), the time in between is logged too.

## Install it

You need `na` version 1. `doing` is optional, and so is [fzf](https://github.com/junegunn/fzf), which `na-show` uses to let you pick from a list.

First get this project, if you don't have it yet. The plugin runs from this folder, so put it somewhere it can stay:

```bash
git clone https://github.com/mckeehan/na-viewer.git ~/src/na-viewer
```

**With Oh My Zsh:** add a link to the plugin:

```bash
ln -s ~/src/na-viewer/zsh "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins/na"
```

Then add `na` to the list of plugins in `~/.zshrc`, for example `plugins=(git na)`.

**Without it:** add this line to the end of `~/.zshrc`:

```bash
source ~/src/na-viewer/zsh/na.plugin.zsh
```

Open a new terminal window and type `na-help`.

To get a newer version later, run `git pull` in the project's folder and open a new window.

## What you get

| Command | What it does |
| --- | --- |
| `na` or `na-next` | Shows the open actions tagged `@na` |
| `na-all` | Shows the open actions, tagged `@na` or not |
| `na-find paint` | Finds open actions by words, project or tag |
| `na-show 6` | Shows one action with its notes, subtasks and time |
| `na-start 6` | Starts an action, and times it with `doing` |
| `na-finish 6` | Marks an action done and stops the clock |
| `na-update 6 --tag errand` | Changes an action: tag, move, finish and more |
| `na-archive` | Moves done actions to the Archive project |
| `na-saved` | Runs a saved search, or lists them |
| `na-help update` | Explains one of these commands, with examples |

- **Leave out the number** to pick from a list, for `na-show`, `na-start`, `na-finish` and `na-update`.
- **Press Tab** to complete commands, options, projects, tags and action numbers. This works for `na` itself too. For `na-show`, Tab offers only what you can do now, so not what is deferred, waiting, on hold, a maybe or in Archive. You can still type the number of any action.
- **Actions you can't do yet are left out:** those deferred to a later day, and those done or cancelled. This is the one change to `na` itself: typed on its own, it leaves out deferred actions. `na next` still shows them.
- **In a [sequential project](projects.md)**, finishing a step gives the next one `@na`. After the last step of a sequential or repeating task, NA Viewer opens so that you can finish the task as well.

## See your next actions when you go to a folder

Add this line to `~/.zshrc`, and `cd` shows the next actions of the folder you go to:

```bash
NA_SHOW_ON_CD=1
```

If you set up `na`'s own prompt hook before, remove that one, or you'll see two lists.

## Remove it

Take `na` out of the plugins in `~/.zshrc` and delete the link, or delete the `source` line. Your todo files stay as they are.
