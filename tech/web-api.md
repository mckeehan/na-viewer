# Web app and API

Off until **Let paired devices use NA Viewer** is on. The page is at `http://localhost:8470`, or another port chosen in Settings > Phone.

## Security

- The app speaks plain `http`, and leaves encryption to the way in, such as a tunnel, proxy or VPN. **This Mac only** listens on this Mac alone; **Any device that can reach it** listens on every network.
- Without a key, nothing but the empty page is served. With one, only the todo files na knows can be read or changed. It can also read the calendar events, reminders and doing log shown in Agenda, a key that only reads included.
- A pairing code works once, for five minutes. The Mac keeps only a hash of each device's key. Removing a device ends its key at once, and that of its Shortcut.
- Every answer tells proxies such as Cloudflare not to store or rewrite it. A cache rule there that overrides these headers would still win, so leave this address out of any.
- The phone's offline copy isn't encrypted by the app. Removing the device erases it the next time the phone reaches the Mac.
- The page can open offline only from an `https` address, as browsers require for service workers.

## Requests

Send `Authorization: Bearer <key>`, and JSON as `Content-Type: application/json`. Errors come back as `{"error": "…"}`.

| Request | |
| --- | --- |
| `POST /api/pair` | `{code, name}` gives `{key}`. The only one that needs no key. With `"only": "read"` the key can't change anything. |
| `GET /api/home` | The lists, files and projects, with counts, and when each project is due for a review. |
| `GET /api/list` | Items, by `view`, `file`, `project` (with `file`) and `q`, a search. Archive is left out, with `archived` saying how much of it would match; `archive=1` includes it. |
| `GET /api/agenda` | The `lines` of a `day`, such as `2026-12-24`, or of today: each an `event`, a `reminder` or an `item`, in the order the Mac shows them. `events` is `on`, `off`, or `denied` by macOS. |
| `GET /api/doing` | The doing log of a `day`. Without `entries` when it couldn't be read. The `mark` of each is `place`, `later`, `meeting`, `done`, `flagged` or `running`, the first that applies. `isRunning` is false for places and things for later. Kept for 20 seconds. |
| `GET /api/markdown` | A list as Markdown; see [below](#markdown). |
| `GET /api/everything` | A copy to use offline: home, every list and file, the agenda from yesterday to a week ahead, and the log of yesterday and today. |
| `POST /api/add` | `{file, text}`, and optionally `project` (`Home:Garden`, else the Inbox), `due`, `isToday`, `isFlagged`, and an `id` of your own: sending the same one again adds nothing. |
| `POST /api/capture` | The same, with only `text` needed; without `file` it goes where Settings > Capture says. Answers in plain words, also when something is wrong. The only request a Shortcut's key can make. |
| `POST /api/shortcut` | `{}` gives a `{key}` for a Shortcut, and the `file` it adds to. |
| `POST /api/change` | `{file, line, text}` as the item was given, and one of `title`, `note`, `state`, `due`, `defer`, `priority`, `isFlagged`, `isToday`, `isNext`, `project`, `subtask`, `repeat`, `addTag` (`name` or `name(value)`), `removeTag`. After closing the last next action of a project, `next` is the item that could take its place. |
| `POST /api/reminder` | `{id, title, due}` as the reminder was given, `due` being its `text`. Finishes it, or refuses if it has changed since: one that repeats keeps its id, so a request sent twice would skip a time. Only reminders in the lists shown can be reached. |
| `POST /api/project` | `{file, project}`, and one of `isReviewed`, `every` (a rule, `never`, or empty for the usual), `isOnHold`, `until`. |
| `POST /api/undo` | `{change}`, the id an addition, change or finished reminder gave, while it is the latest. |

An item sent to `/api/change` that has changed on the Mac since isn't overwritten; the request is refused.

## Markdown

`GET /api/markdown` answers in plain text; [Lists as Markdown](../docs/markdown.md) has the format.

- `view` is a list's name or id. Without it, it is na's saved search `available`, or Next Actions if there is none.
- `archive=1` includes Archive.
- `by` is `tag`, the default, or `project`.
- The context is the first tag without a value, passing over marks of status such as `na`, `flagged`, `today` and `waiting`; `Item.context` has them all.
- Jira keys are linked when a todo file has a `/browse/` link to an item of the same Jira project.
