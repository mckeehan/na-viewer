# Themes

**Settings > Themes** has System, which follows your Mac, Light, Dark, Paper, Solarized Light and Dark, Nord, Dracula and Gruvbox.

## Your TaskPaper themes

TaskPaper stylesheets (`.less`) work as they are. Those in TaskPaper's own folder are listed by themselves. **Add Theme** adds others.

## Making your own

A theme is a text file. This one is dark, with orange accents:

```less
@text-color: #e8e0d0;
@background-color: #18141e;
@tint-color: orange;
item[data-type="project"] { color: hotpink; }
run[tag="data-errand"] { color: black; background-color: greenyellow; }
```

| Line | What it changes |
| --- | --- |
| `@text-color` | The text |
| `@background-color` | The window's background |
| `@tint-color` | Links, selections and other accents |
| `item[data-type="project"]` | Project names, here in pink |
| `run[tag="data-errand"]` | The `@errand` tag, here black on green. For another tag, put its name after `data-`. |

Colors can be names, such as `orange`, or codes, such as `#e8e0d0`.

To use it:

1. Save it as a file ending in `.less`, such as `Evening.less`.
2. In **Settings > Themes**, choose **Add Theme** and pick the file.
3. Select it in the list.

Adding a theme makes a copy. To change it later, click **Show Folder** there and edit the copy. You see the change when you go back to NA Viewer.

Themes can also set fonts, bold, italics and strikethrough. [The technical notes](../tech/themes.md) list everything that is used.

## Text size

In **Settings > Themes**, drag **Text Size** at the top. You choose the size of your actions, and everything else in the main window grows and shrinks with it: tags, headings, lists, buttons and details. The side panels get wider for larger text.

⌘+ and ⌘- change it one step at a time from the main window, and ⌘0 goes back to normal.

If a theme sets a text size of its own, your choice makes that larger or smaller. The phone page isn't affected.
