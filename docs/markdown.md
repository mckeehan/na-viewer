# Lists as Markdown

Fetch any of your lists as a Markdown checklist from another computer, with one command:

```markdown
- Desk
    - [ ] Pay the water bill due:2026-12-24
    - [/] Compare train times

- Errand
    - [/] Order seeds for spring
```

## Setting it up

First [turn on access](phone.md#setting-it-up) on the Mac, and make sure the other computer can reach it. Choose **Settings > Phone > Pair a Device**. On the other computer, run this with your own code and address:

```bash
(umask 077; curl -s https://na.example.com/api/pair -H 'Content-Type: application/json' -d '{"code": "ABCD EFGH", "name": "Laptop", "only": "read"}' | sed 's/.*"key":"\([^"]*\)".*/header = "Authorization: Bearer \1"/' > ~/.na-viewer)
```

This saves a key in `~/.na-viewer` that can read your lists but not change them.

## Getting a list

```bash
curl -sK ~/.na-viewer https://na.example.com/api/markdown
```

You get your `na` search named `available`, or Next Actions if you have none. Add to the address for something else:

- `?view=work` gives another list, by its name. Write spaces as `%20`.
- `?by=project` puts the actions under headings by file and project.

With either in the address, put it in quotes.

## Reading it

Actions are grouped by context: the first tag that isn't about status and has no value, such as `@desk` or `@errand`. Those without one are under **Other**. In each group, what is due soonest comes first, and the rest are in order of name.

| Mark | Meaning |
| --- | --- |
| `[ ]` | To do |
| `[/]` | Flagged or started |
| `[?]` | Waiting |
| `[x]` | Done |
| `[-]` | Cancelled |

Jira keys become links if one of your todo files has a link to the same Jira project.
