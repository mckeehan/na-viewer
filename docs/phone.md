# NA Viewer on your phone or iPad

Your Mac can serve a small web app that shows your lists on a phone or tablet. You can plan your day, add, finish and edit actions, review projects, and search.

## Before you start

- NA Viewer has to be running, and the Mac awake.
- Your phone needs a way to reach the Mac: the same network, a private network such as a VPN, or a tunnel. NA Viewer doesn't set that up.
- **NA Viewer doesn't encrypt the connection itself**, so use a way in that does, with an `https` address. The app also needs that to open while you are offline.

## Setting it up

1. On the Mac, turn on **Settings > Phone > Let paired devices use NA Viewer**.
2. Leave **Accept connections from** at **This Mac only** if you use a tunnel running on the Mac. Otherwise choose **Any device that can reach it**.
3. On the phone, open the address, add the page to the Home Screen, and open it from there.
4. On the Mac, choose **Pair a Device**, and type the code on the phone. It works once, for five minutes.

While this is on, closing the window on the Mac doesn't quit NA Viewer.

## What it shows

<img src="images/phone.jpg" alt="The Agenda screen on a phone" width="280">

- **Agenda** opens first. It is the [Agenda](agenda.md) of the Mac: the day's actions, calendar events and Apple Reminders, your doing log, and a list of your choice. Tap Yesterday, Tomorrow or an arrow to change the day, or **Other day** for any date. Tap **Project** or **Context** to choose what the tasks are grouped by; a [context](getting-started.md#contexts) is a tag such as `@phone`, and flagged actions come first under each. Tap a section's title, or a heading inside it, to fold it up; the folded Agenda bar shows what comes next. The phone remembers these choices for itself, apart from the Mac's.
- **Lists** has the lists in the Mac's left panel, the rest under **More**, and your todo files with their projects.
- **Today** is what you tagged `@today`.
- **Review** lists the [projects due for a review](review.md), and its badge counts them. Open one, look through its actions, and tap **Mark Reviewed**. The button turns green to say it's done, then the next project slides in. If you marked one by mistake, tap **Undo** in the message at the bottom, and it's due again.
- **Search** takes words, tags, or a whole [search](lists.md).

What is in [Archive](lists.md#archive) is left out. If a list or search has more there, a button at its end, such as **Show 2 in Archive**, adds it to that list. This is separate from the switch on the Mac, and needs a connection.

Tap an action to open it. **Start** marks it in progress, and starts a [doing](doing.md) entry if you use doing; the button then becomes **Pause**. **Finish** completes it, as tapping its circle does. **Close** only closes the screen: changes are saved as you make them.

You can change everything else there too: title, note, dates, [repeat rule](dates.md), status, project, priority, tags and subtasks. For example, to have "Water the plants" come back every three days, tap **Repeat**, type `every 3 days`, and press return.

At the top of a project, **Put on Hold** sets the whole project aside. **More…** defers it to a date or changes how often it is reviewed.

When you finish the only next action of a project, the message at the bottom names the step after it. Tap **Make Next** to make that your next action.

### On an iPad

An iPad is set up and paired the same way, and shows the same things in a layout like the Mac app's:

- Your lists and todo files stay on the left, in place of the buttons at the bottom.
- With the iPad on its side, an action opens in a panel on the right. The list stays usable next to it, so you can tap one action after another. Held upright, the panel slides over the list instead.
- Agenda puts timed events and actions in a column of their own when there is room.

When NA Viewer shares the screen with another app and gets narrow, it changes to the phone's layout.

### Your calendar, reminders and doing log

The phone shows calendar events only if you turned them on in the Mac's **Settings > Calendars**, and only from the calendars checked there. It shows [Apple Reminders](reminders-and-calendars.md#apple-reminders) the same way: once they are on in **Settings > Reminders**, from the lists checked there. Tap a reminder's circle to finish it. It shows your doing log unless you turned doing off.

Every paired device can see all three, so uncheck a calendar or list you don't want on your phone.

## Without a connection

The phone shows your lists as they last were, and the agenda from yesterday to a week ahead. You can still add actions; they are sent when the app is open and reaches the Mac again. Finishing, also of reminders, and editing and reviewing need a connection.

If an action changed on the Mac in the meantime, the phone says so and shows the new version instead of overwriting it.

## An iPhone Shortcut

To add an action by typing or speaking, without opening the app, choose **More > Set Up an iPhone Shortcut** in the phone app and follow the steps. You can then run it from the Home Screen, the Action button or Siri.

The Shortcut can only add actions, and it needs the Mac. Don't share it, as it contains a key.

## Lost or old phones

Choose **Remove** beside the device in **Settings > Phone**. It is shut out at once. The phone keeps its copy of your lists, agenda and doing log until it next reaches the Mac.
