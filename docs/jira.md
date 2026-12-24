# Import from Jira

`jira-to-na` is a separate command that keeps a todo file in step with a Jira search, such as everything assigned to you. It only reads Jira.

## Setting it up

1. Install Atlassian's [acli](https://developer.atlassian.com/cloud/acli/), and sign in with `acli jira auth login`.
2. In NA Viewer's folder, build the command with `./scripts/build-jira-to-na.sh`.
3. Create `~/.config/jira-to-na/config.json5`:

```json5
{
  file: '~/work/jira.na-taskpaper',         // required; its folder has to exist
  site: 'https://example.atlassian.net',    // required, for links
  jql: 'assignee = currentUser() AND statusCategory != Done',  // required
  project: 'JIRA Tasks',                    // where new items go
  tags: ['na'],                             // given to new items
  statusTags: { 'In Progress': ['flagged'], 'Blocked': ['waiting'] },
}
```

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
