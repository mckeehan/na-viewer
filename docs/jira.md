# Import from Jira

`jira-to-na` is a separate command that keeps a todo file in step with a Jira search, such as everything assigned to you. It only reads Jira.

## Setting it up

1. Install Atlassian's [acli](https://developer.atlassian.com/cloud/acli/), and sign in with `acli jira auth login`.
2. In NA Viewer's folder, build the command with `./scripts/build-jira-to-na.sh`.
3. Make a folder for the settings:

   ```bash
   mkdir -p ~/.config/jira-to-na
   ```

4. In a text editor, save this as `~/.config/jira-to-na/config.json5`, with your own values:

```json5
{
  // The todo file to fill. Its folder has to exist.
  file: '~/work/jira.na-taskpaper',

  // Your Jira address, used for links
  site: 'https://example.atlassian.net',

  // Which items to copy: here, assigned to me and not done
  jql: 'assignee = currentUser() AND statusCategory != Done',
}
```

That is all it needs. Lines starting with `//` are notes for you, and you can leave them out. There is more about [the file's format](../tech/jira-to-na.md#the-settings-file) in the technical notes.

### Optional settings

Add any of these before the closing `}`:

```json5
  // The project in the todo file that new items go to
  project: 'JIRA Tasks',

  // Tags every new item gets, without the @
  tags: ['na', 'office'],

  // Extra tags while an item has a certain status in Jira
  statusTags: {
    'In Progress': ['flagged'],
    'Blocked': ['waiting'],
  },
```

| Setting | If you leave it out |
| --- | --- |
| `project` | New items go to "JIRA Tasks" |
| `tags` | New items get `na`, which makes them next actions. If you set your own tags, include `na` to keep that. |
| `statusTags` | The status adds no tags; see [below](#tags-that-follow-the-status) |

### Choosing the items

`jql` is a search in Jira's own language, the same as in Jira's advanced search. The one above means "assigned to me, and not done". To copy only one Jira project, you could use:

```text
project = GD AND assignee = currentUser() AND statusCategory != Done
```

Try your search in Jira first: what it lists there is what you get here.

### Tags that follow the status

With the `statusTags` above:

- When an item moves to In Progress in Jira, it gets `@flagged`, so it stands out.
- When it moves to Blocked, `@flagged` is removed and it gets `@waiting`.
- In any other status, it has neither.

The names have to match your statuses in Jira. Tags change only when the status does, so if you remove `@flagged` yourself, it stays off until then.

## Running it

See what would change, without writing anything:

```bash
dist/jira-to-na --preview
```

Then do it:

```bash
dist/jira-to-na
```

It can also [run every hour](../tech/jira-to-na.md#running-it-on-a-schedule).

## What it does

Each Jira item becomes an action such as `GD-1 Its summary @na @jira(In Progress)`, with its link in the note.

- An item your search no longer finds is marked done.
- One that comes back, or that you finished while Jira still lists it, is reopened.
- To keep one off your list, cancel it.
- You can add notes and tags, or move items to another project; those stay. The title follows Jira.
- Actions without the `@jira` tag, and everything in Archive, are left alone.
