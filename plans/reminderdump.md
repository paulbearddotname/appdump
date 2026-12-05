# Plan: reminderdump

`reminderdump` writes an iCalendar (`.ics`) file for each incomplete reminder in Apple Reminders, in a folder per list.

Read [appdump.md](appdump.md) first: it covers the interface, output, naming, the `join` of the two streams, and the tests that all four tools share.
`reminderdump` is built the same way as [eventdump](eventdump.md), and shares its iCalendar helpers.

## Usage

```text
reminderdump version 1.0.0
Copyright (c) 2026 Paul Beard.
Website: paulbeard.name

reminderdump writes an iCalendar (.ics) file for each incomplete reminder in Apple Reminders, in a folder per list.

Usage: reminderdump [-h] [-n] [-d] DEST

Options:
 -h   show this help
 -n   dry run: print the changes without making them
 -d   delete .ics files in DEST for reminders that are completed or no longer in Reminders
 DEST destination directory

Examples:
  Back up every list, removing completed and deleted reminders
    reminderdump -d ~/Backups/Reminders

Limitations:
  completed reminders are left out
  repeat rules are lost, so a repeating reminder is written once
  subtasks are written as separate reminders
  tags, sections, URLs, images and location alerts are left out
```

## Layout

```text
DEST/
    Shopping/
        2026-12-05 Milk.ics
        Buy stamps.ics
    Work/
        2026-12-10 170000 Send invoice.ics
```

- One folder per list, named after it by the shared cleaning rules.
  Two lists with the same name in different accounts are told apart by the hash of each one's id.
- One file per reminder, named `<date> <title>.ics`, or `<title>.ics` when it has no due date.
  - The date is the due date: `YYYY-mm-dd HHMMSS` for a reminder due at a time, and `YYYY-mm-dd` for one due on a day.
    A reminder with no due date has no date in its name.
    Setting, changing or removing a due date renames the file; with `-d`, the old name is deleted.
  - The title is the reminder's name.
  - If two reminders in a list would get the same name, each gets the hash of its `id` (`x-apple-reminder://...`), as the shared plan describes.
- Completed reminders are left out.
  A reminder completed since the last run is treated like a deleted one: its file is kept without `-d`, and deleted with it.
- The existing stream lists only `*.ics` files, anywhere under `DEST`, so with `-d`, `reminderdump` deletes nothing else.

## Reading Reminders

The JXA program prints one JSON line per list (so that an empty list still counts), then one per incomplete reminder.
It asks Reminders for only those, with `list.reminders.whose({completed: false})`, then fetches each property for all of them at once:

| Property | iCalendar |
| --- | --- |
| `id` | `UID` |
| `name` | `SUMMARY` |
| `body` | `DESCRIPTION` |
| `creationDate` | `CREATED` |
| `modificationDate` | `DTSTAMP` and `LAST-MODIFIED`, and the file's modification time |
| `dueDate`, `alldayDueDate` | `DUE` in UTC, or `DUE;VALUE=DATE` for a reminder due on a day with no time |
| `remindMeDate` | `VALARM` with `TRIGGER;VALUE=DATE-TIME:...` and `ACTION:DISPLAY` |
| `priority` | `PRIORITY`: Reminders uses iCalendar's own scale (0 none, 1 high, 5 medium, 9 low), so it is copied as it is |
| `flagged` | `X-APPLE-FLAGGED:TRUE` |

- Every reminder written is incomplete, so each `VTODO` has `STATUS:NEEDS-ACTION`.
- Each file is one `VCALENDAR` holding one `VTODO`, with `X-WR-CALNAME` set to the list's name.
- The JXA program also gives each reminder its file-name date, in local time, or an empty one when it has no due date.
- As in `eventdump`, `jq` builds each reminder's text in memory to give the wanted stream its size, and after the join builds it again for only the reminders that changed, which are written straight into `DEST`.
  Nothing is written for an unchanged reminder.
- Implementation step: time a list with thousands of completed reminders.
  The `whose` filter is evaluated by Reminders, so it should skip them cheaply; if it doesn't, this is the case for the EventKit helper the shared plan mentions.

## Limitations

These expand on the help's `Limitations:`, for the README.
Apart from completed reminders, which are left out by choice, they are there because Reminders' scripting interface gives less than the app shows:

- Completed reminders are left out.
- Repeat rules aren't available, so a repeating reminder is written as a single one.
- Subtasks are written as separate reminders, without the link to their parent.
- Tags, sections, URLs, images, location alarms and early reminders aren't exported.
- Smart lists aren't exported, as they hold no reminders of their own.

## Tests

Following the shared plan, with a stub `osascript` printing fixture reminders:

- A reminder with a due date and time, one due on a day with no time, and one with no due date, each giving the right date form in its file name, or none.
- A reminder whose due date is removed: it is renamed without a date.
- A flagged reminder, each priority, and one with an alert.
- A reminder that is completed between two runs: its file is kept without `-d`, and deleted with it.
- A reminder whose due date changes: the file is renamed, and the old one is deleted with `-d`.
- Notes with characters that need escaping, and lines longer than 75 bytes.
- Two lists with the same name, and an empty list.
