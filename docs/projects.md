# Projects

**Item > New Project** (⌥⌘N) adds a project, or one inside another. Select a project to rename it, add a note, or change its status.

## The next step

In many projects, one action leads to the next. NA Viewer helps you keep one of them tagged `@na`.

Say a project looks like this:

```text
Trip to the Coast:
	- Compare train times @na
	- Reserve the cottage
	- Make a packing list
```

Finish "Compare train times", and the project has no next action left. A bar at the bottom suggests **Next step: "Reserve the cottage"**. Click **Make Next Action** (⇧⌘N) to tag it `@na`, or ignore it. Actions that are waiting or [put off until later](dates.md#putting-something-off) are skipped. While the project still has another action tagged `@na`, nothing is suggested.

### Changing when it suggests

This is up to a tag on the project. Select the project, and type the tag in the **Tags** field of its details:

| Tag | What it does |
| --- | --- |
| None | Suggests a step after you finish an action tagged `@na` |
| `projecttype(sequential)` | Suggests one after any action, tagged `@na` or not |
| `projecttype(parallel)` | Never suggests one, as the order doesn't matter |
| `projecttype(singleaction)` | Never suggests one, for lists of unrelated actions |

A task with steps can have one of these tags too, and then it counts as a project of its own. For example, "Change the filter" can be `projecttype(sequential)` with the steps "Buy a filter" and "Put it in", in a project of unrelated actions. If such a task [repeats](dates.md#repeats), only its first step is tagged `@na` the next time.

If you finish the last step in the terminal with [`na-finish`](zsh.md), NA Viewer opens and shows that task. A bar at the top says that every step is done. Click **Finish**, or **Finish and Repeat** if the task comes back, or **Not Yet** to leave it open.

In the file, the project's line is then `Trip to the Coast: @projecttype(sequential)`. Projects exported from OmniFocus have these tags already.

**Be careful with other tags on a project.** If a tag's value has a space in it, as in `@review(every 2 weeks)`, `na` no longer sees that line as a project, and lists its actions under the project above. The tags in this table are safe. To set a review schedule, a hold or a date, use the controls in the project's details, which avoid the problem.

## Later and on hold

In a project's details, or by right-clicking it, you can:

- **Put it on hold.** Its actions leave your working lists, Agenda and reminders until you make it active again.
- **Defer it** to a date. Its actions come back by themselves then. Anything overdue still shows.

Both cover the projects inside it. Everything that waits is listed under **Deferred**, and the project still comes up for [review](review.md).

`na` doesn't know about projects on hold, so `na next` still lists their actions.
