# zsh plugin

For how to install and use it, see [na in your shell](../docs/zsh.md).

- `zsh/na.plugin.zsh`: the functions, and the help that `na-help` shows. The name is what Oh My Zsh and other plugin managers look for.
- `zsh/_na`: completion. Commands and options are read from `na --help`, so they follow the installed version.
- `zsh/na-plugins`: plugins for `na` 1.x that `na-start`, `na-finish` and `na-show` run by path (`na update --plugin <path>`), so nothing has to be installed in `na`'s own plugin folder. They work with the Ruby 2.6 that comes with macOS.

Details:

- The extension of todo files comes from `ext` in `na.rc`, or is `taskpaper`.
- `na next` numbers lines from 0 and `na update FILE:LINE` from 1, so the functions add one.
- `na` doesn't pass on what a plugin prints, so `na-show` runs `ShowDetails.rb` twice: once in `na` to keep the actions in a temporary file, and once by itself to show one.
- `na-finish` opens NA Viewer with a `naviewer://item` link, after `na` has changed the file. Over SSH it only prints a reminder.
- `DOING_BIN` overrides where `doing` is, as in the app.
- The `cd` hook does nothing in subshells, so `$(cd folder && pwd)` stays clean.
