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

You do this once for each computer. In these examples, the Mac is at `https://na.example.com`; use your own address.

1. On the Mac, [turn on access](phone.md#setting-it-up), and make sure the other computer can reach it.
2. Choose **Settings > Phone > Pair a Device**. You get a code that works for five minutes.
3. On the other computer, run this with your code in place of `ABCD EFGH`, and a name for the computer in place of `Laptop`:

```bash
(umask 077; curl -s https://na.example.com/api/pair -H 'Content-Type: application/json' -d '{"code": "ABCD EFGH", "name": "Laptop", "only": "read"}' | sed 's/.*"key":"\([^"]*\)".*/header = "Authorization: Bearer \1"/' > ~/.na-viewer)
```

The command does three things:

- It trades the code for a key. `"only": "read"` means the key can read your lists but not change them.
- It saves the key in the file `~/.na-viewer`, in a form `curl` can use.
- `umask 077` makes that file readable only by you.

The computer is now listed under the name you gave it in **Settings > Phone**, where you can remove it.

## Getting a list

```bash
curl -sK ~/.na-viewer https://na.example.com/api/markdown
```

`-K` tells `curl` to take the key from the file, and `-s` hides its progress. You get your `na` search named `available`, or Next Actions if you have none.

For another list, add `?view=` and its name. This gets a search you saved in `na` as `errands`:

```bash
curl -sK ~/.na-viewer 'https://na.example.com/api/markdown?view=errands'
```

Built-in lists work too. Write a space as `%20`, as in `?view=next%20actions`.

To group by file and project instead of context, add `by=project`. With both, put `&` between them:

```bash
curl -sK ~/.na-viewer 'https://na.example.com/api/markdown?view=errands&by=project'
```

Keep the quotes around the address, or your shell may misread the `?` and `&`.

To save a list as a file, add `> errands.md` at the end.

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
