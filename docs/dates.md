# Dates and repeats

Set dates in the details panel. Type them the way you would say them (`tomorrow`, `fri`, `next week`, `+3 days`, `2027-03-01 14:00`), use the quick buttons, or pick from the calendar.

## Due

The date something has to be done, with a time if it matters. On that day the action is in Today and in [Agenda](agenda.md); after it, it is marked overdue. You can get [a reminder](reminders-and-calendars.md#reminders) too.

## Putting something off

A **defer** date says when you can start. Until then the action stays out of Next Actions, Today and the other working lists. It comes back by itself.

- **Deferred** lists everything that is waiting.
- **Everything** and **Tags** still show such actions, dimmed.
- An overdue action always shows, whatever its defer date.

Deferring an action also puts off its subtasks. You can [defer a whole project](projects.md#later-and-on-hold) as well.

`na` itself doesn't hide deferred actions, so `na next` still lists them.

## Repeats

Give an action a repeat rule, and finishing it leaves the next one in its place, with its note and subtasks. For example:

- `every month`
- `every 2 weeks`
- `every weekday`
- `every week on monday and thursday`
- `every month on day 16`
- `every month on the last day`

The due date moves on, or the defer date if there is no due date. If the action has both, they stay the same distance apart. Dates that have already passed are skipped.

Turn on **Count from the day it's finished** for things that depend on when you last did them, such as changing a filter. In the file, that is `after completion` at the end of the rule.

Cancelling an action doesn't repeat it. If you finish one with `na complete`, NA Viewer offers to create the next.
