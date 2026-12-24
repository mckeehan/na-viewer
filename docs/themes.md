# Themes

**Settings > Themes** has System, which follows your Mac, Light, Dark, Paper, Solarized Light and Dark, Nord, Dracula and Gruvbox.

## Your TaskPaper themes

TaskPaper stylesheets (`.less`) work as they are. Those in TaskPaper's own folder are listed by themselves. **Add Theme** adds others.

## Making your own

A theme can be this short. Save it as a `.less` file, and add it:

```less
@text-color: #e8e0d0;
@background-color: #18141e;
@tint-color: orange;
item[data-type="project"] { color: hotpink; }
run[tag="data-errand"] { color: black; background-color: greenyellow; }
```

After you edit a theme, go back to NA Viewer to see the change. Colors, fonts, bold, italics and strikethrough are used; [the full list](../tech/themes.md) says what isn't.

## Text size

⌘+ and ⌘- change the size of text, and ⌘0 goes back to normal.
