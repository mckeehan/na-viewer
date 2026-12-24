# Import from Jira

`jira-to-na` is a separate command that keeps a todo file in step with a Jira search, such as everything assigned to you. It only reads Jira.

## Setting it up

1. Install Atlassian's [acli](https://developer.atlassian.com/cloud/acli/), and sign in with `acli jira auth login`.
2. In NA Viewer's folder, build the command with `./scripts/build-jira-to-na.sh`.
3. Create `~/.config/jira-to-na/config.json5` with your settings:

```json5
{
  file: '~/work/jira.na-taskpaper',
  site: 'https://example.atlassian.net',
  jql: 'assignee = currentUser() AND statusCategory != Done',
  project: 'JIRA Tasks',
  tags: ['na'],
  statusTags: { 'In Progress': ['flagged'], 'Blocked': ['waiting'] },
}
```

| Setting | What it is |
| --- | --- |
| `file` | The todo file to fill. Its folder has to exist. |
| `site` | Your Jira address, used for links |
| `jql` | Which items to copy; see below |
| `project` | The project in the file that new items go to. "JIRA Tasks" if you leave it out. |
| `tags` | Tags every new item gets. `na` if you leave it out, so they are next actions. |
| `statusTags` | Extra tags that depend on an item's status in Jira; see below. Optional. |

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
