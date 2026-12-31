# Dates and repeats

Select an action, and set its dates in the details panel. You can pick from the calendar, use the quick buttons, or type:

| Type | For |
| --- | --- |
| `today`, `tomorrow` | That day |
| `friday 17:00`, `tomorrow 5pm` | That day, at that time |
| `fri` | The coming Friday |
| `next week` | Monday of next week |
| `today +3 days` | Three days from now |
| `2027-03-01` | That date |
| `2027-03-01 14:00` | That date and time |

Keep the `today` in `today +3 days`. Without it, the time of day is saved as well.

An action can have two dates. Say you have to renew your passport by March 1, but can't apply before January 15. Make it **due** on March 1 and **defer** it to January 15. You won't see it among your next actions until January 15, and it is marked overdue after March 1.

## Due

The date something has to be done, with a time if it matters. On that day the action is in Today and in [Agenda](agenda.md); after it, it is marked overdue. You can get [a reminder](reminders-and-calendars.md#reminders-about-your-actions) too.

## Putting something off

A **defer** date says when you can start. Until then the action stays out of Next Actions, Today and the other working lists. It comes back by itself.

- **Deferred** lists everything that is waiting.
- **Everything** and **Tags** still show such actions, dimmed.
- An overdue action always shows, whatever its defer date.

Deferring an action also puts off its subtasks. You can [defer a whole project](projects.md#later-and-on-hold) as well.

`na` itself doesn't hide deferred actions, so `na next` still lists them.

## Repeats

Some actions come back: paying a bill, changing a filter. Give one a repeat rule, and finishing it adds the next one.

For example, "Pay the water bill" is due on January 10:

1. Select it, and find **Repeat** in the details panel.
2. Type `every month`, or choose it from the button beside the field. The panel shows when the next one would be.
3. Finish the action as usual. It is marked done, and a new "Pay the water bill" is below it, due on February 10.

Notes and subtasks are copied to the new one. If the action also has a defer date, that moves along by the same amount.

### Rules you can use

| Rule | If you finish the one due on | The next is due on |
| --- | --- | --- |
| `every 2 weeks` | Monday, January 4 | Monday, January 18 |
| `every weekday` | Friday, January 8 | Monday, January 11 |
| `every week on monday and thursday` | Monday, January 4 | Thursday, January 7 |
| `every month on day 16` | January 16 | February 16 |
| `every month on the last day` | January 31 | February 28 |

If you finish one very late, dates that have already passed are skipped. An action with a defer date but no due date repeats from its defer date.

### Counting from when you finish

Some things depend on when you last did them. Suppose you change a filter `every 3 months`. It was due on January 10, but you did it on January 20:

- Normally, the next one is due on April 10, three months after the old date.
- With **Count from the day it's finished** turned on, it is due on April 20.

In the file, this adds `after completion` to the rule: `@repeat(every 3 months after completion)`.

### Good to know

- Cancelling an action doesn't repeat it.
- If you finish one with `na complete` or in another app, NA Viewer offers to add the next, or [adds it by itself](actions.md#finishing-somewhere-else) if you turn that on.
