# eventdump Specification

This document specifies what `eventdump` does, and the qualities its design relies on.
It describes behaviour, not how any particular version is written.

## Purpose

`eventdump` keeps a folder of iCalendar (`.ics`) files in step with Apple Calendar, one file for each event, in a folder per calendar.
Each run writes only what changed, and prints nothing when nothing did.

## Terms

- **Calendar**: a calendar in Apple Calendar that can be changed.
  Subscribed calendars, and others that can't be changed, are left out.
- **Destination**: the directory the files go in, `DEST`.
- **Event**: an event in a calendar that Calendar shows on at least one date.
  A repeating event is one event.
  A repeating event whose every date was deleted is still in Calendar's scripting interface, but Calendar shows it nowhere, so it is not an event.
- **Id**: Calendar's own id for an event, its `uid` in the scripting interface, and EventKit's `calendarItemIdentifier`.
  An event's id never changes.
- **UID**: an event's iCalendar UID, EventKit's `calendarItemExternalIdentifier`, as other calendar apps and servers know it.
  It can change, such as when an event moves to another calendar.
- **Hash**: a 32-bit FNV-1a hash, as 8 lower-case hex digits, of the UTF-8 bytes of the event's UID.
  When an event's UID changes, so does its hash, and so its file's name.
- **Wanted file**: a file that should be in the destination, worked out from Calendar without writing anything.
- **Existing file**: a file in the destination, at any depth, whose name ends in `.ics` or `.ics.tmp`, and that isn't hidden or in a hidden directory.
- **Key**: a path with its ASCII letters in lower case, used to compare paths ignoring case, as APFS volumes usually do.

## Invocation

```text
eventdump [-h] [-n] [-d] DEST
```

| Option | Effect |
| --- | --- |
| `-h` | Print the usage text to standard error and exit successfully. |
| `-n` | Dry run: print the changes a real run would make, and change nothing. |
| `-d` | Also delete existing files that are not wanted. |
| `DEST` | The destination directory, which must already exist. |

`DEST` is never created, so that a backup drive that isn't mounted is an error rather than a new directory on the startup disk.

## Usage text

The usage text is exactly this, where `<version>` is the tool's version, as `X.Y.Z`.
Wherever the tool's name follows `Usage:`, or starts an example's command, it is the name the script was run as, without its directory.

```text
eventdump version <version>
Copyright (c) 2026 Paul Beard.
Website: paulbeard.name

eventdump writes an iCalendar (.ics) file for each event in Apple Calendar, in a folder per calendar.

Usage: eventdump [-h] [-n] [-d] DEST

Options:
 -h   show this help
 -n   dry run: print the changes without making them
 -d   delete .ics files in DEST for events that are no longer in Calendar
 DEST destination directory

Examples:
  Back up every calendar, removing deleted events
    eventdump -d ~/Dumps/Calendars

Limitations:
  subscribed calendars, and other calendars that can't be changed, are left out
  the Scheduled Reminders calendar is left out, by its English name, as reminderdump writes its reminders
  repeating events are written in the Mac's time zone
  changes to one occurrence of a repeating event are lost
  attachments and travel time are left out
```

## Validation

Each failure prints a message to standard error and exits with a non-zero status, before anything is read or changed.

| Condition | Message |
| --- | --- |
| Unknown option, a missing or extra argument, or an empty `DEST` | the usage text |
| `DEST` is not a directory | `DEST is not a directory` |

## Behaviour

### Reading Calendar

- Calendar is read through its scripting interface, which launches it if it isn't running, and leaves it running.
- Which events Calendar shows is read from EventKit, by searching every calendar from a day before the first event's start to five years after the last start or deleted date, a few years at a time.
  An event that EventKit's search doesn't find, by its id, is left out.
- Each event's UID is read from EventKit too, as Calendar's scripting interface gives only its id.
  An event with no UID in EventKit has its id as its UID.
- Each property is fetched for every event in a calendar at once, rather than one event at a time.
  Attendees and alerts are fetched the same way where Calendar allows, and otherwise one event at a time.
  The properties are the scripting interface's `uid`, `summary`, `startDate`, `endDate`, `alldayEvent`, `location`, `description`, `url`, `status`, `recurrence`, `excludedDates` and `stampDate`, which is the modification date.
  Attendees' are `displayName`, `email` and `participationStatus`, and those of `displayAlarms`, `soundAlarms` and `mailAlarms` are `triggerInterval`, in minutes, and `triggerDate`.
- The calendar called `Scheduled Reminders` is left out, as `reminderdump` writes its reminders.
- EventKit asks for access to Calendars on the first run, and waits up to five minutes for an answer.
- If Calendar or EventKit can't be read, `Calendar can't be read. If access was refused, allow it in System Settings > Privacy & Security > Automation, and in Calendars` is printed on standard error, and the run fails.

### Wanted files

Each event gives one wanted file: `<calendar>/<date> <title> <hash>.ics`.

- The date is the event's start, in local time: `YYYY-MM-DD HHMMSS`, or `YYYY-MM-DD` for an all-day event.
- The title is the event's summary.
- Every file has the hash, as titles and times repeat, such as a weekly meeting.
- Calendars with the same name share a folder.
- Names are made safe:
  - `/` and `:` become `-`, and control characters become a space.
  - Runs of spaces become one, and spaces and `.` are trimmed from the start, and spaces from the end, so that no file is hidden.
  - A title is then cut to 50 characters, counted as Unicode code points, and spaces trimmed from its end again, so that even a name of four-byte characters stays under the 255-byte limit.
  - A name that is left empty becomes `Untitled`.
  - Folder names are not cut.
- The wanted file's size is the size of its content in bytes, worked out without writing it.
- Its modification time is the event's modification date, or its start when it has none.

### Content

Each file is one `VCALENDAR`, with lines ending in CRLF, and lines longer than 75 bytes folded without splitting a character:

| Property | Value |
| --- | --- |
| `VERSION`, `PRODID`, `CALSCALE` | `2.0`, `-//Paul Beard//eventdump <version>//EN`, `GREGORIAN` |
| `X-WR-CALNAME` | The calendar's name |
| `UID` | The event's UID |
| `DTSTAMP` | The modification date, or the start, in UTC |
| `LAST-MODIFIED` | The modification date, in UTC, when there is one |
| `DTSTART`, `DTEND` | See below |
| `SUMMARY`, `LOCATION`, `DESCRIPTION`, `URL` | When not empty |
| `STATUS` | `CONFIRMED`, `TENTATIVE` or `CANCELLED`, when Calendar gives one |
| `RRULE` | The repeat rule, for a repeating event |
| `EXDATE` | One for each date excluded from a repeating event |
| `ATTENDEE` | One for each attendee with an email address, with `CN` and `PARTSTAT` |
| `VALARM` | One for each alert: `AUDIO` for a sound alert, otherwise `DISPLAY`, triggered at a time or at a number of minutes from the start |

- Text values are escaped, and lines folded, as RFC 5545 requires.
- `DTSTART`, `DTEND` and `EXDATE` are:
  - A date for an all-day event, with `DTEND` the day after its last day.
  - A local time with no time zone for a repeating event, so that it repeats at the same time of day.
  - A UTC time otherwise.
- The same event always gives the same bytes: nothing in the file depends on when the run happened.

The lines are in exactly this order, as the file's size, which decides whether it is rewritten, depends on them.
Lines in brackets are left out when they have no value.

```text
BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//Paul Beard//eventdump <version>//EN
CALSCALE:GREGORIAN
[X-WR-CALNAME:<text>]
BEGIN:VEVENT
UID:<text>
DTSTAMP:<UTC time>
[LAST-MODIFIED:<UTC time>]
DTSTART:<time>, or DTSTART;VALUE=DATE:<date>
DTEND:<time>, or DTEND;VALUE=DATE:<date>
[SUMMARY:<text>]
[LOCATION:<text>]
[DESCRIPTION:<text>]
[URL:<URL>]
[STATUS:<status>]
[RRULE:<rule>]
[EXDATE:<time>, or EXDATE;VALUE=DATE:<date>]...
[ATTENDEE[;CN=<name>];PARTSTAT=<status>:mailto:<email>]...
[an alert]...
END:VEVENT
END:VCALENDAR
```

- A UTC time is `YYYYMMDDTHHMMSSZ`, a local time is `YYYYMMDDTHHMMSS`, and a date is `YYYYMMDD`, in local time.
  Fractions of a second are dropped.
- In a text value, marked `<text>`, a backslash, `;` and `,` get a backslash in front, and each line break, whether CRLF, CR or LF, becomes `\n`.
- A folded line is broken so that each line has as many characters as fit in 75 bytes, not counting the CRLF.
  Each line after the first starts with a space, which counts towards its 75 bytes.
- The calendar's name is as Calendar gives it, not made safe.
- `URL` and `RRULE` are as Calendar gives them, not escaped, and without any `RRULE:` that Calendar puts in front of the rule.
- The last day of an all-day event is the local date one second before its end.
  An end that is missing or not after the start counts as one second after the start, so the event lasts one day.
  Any other event with no end has its start as its `DTEND`.
- `PARTSTAT` is `ACCEPTED`, `DECLINED` or `TENTATIVE`, and `NEEDS-ACTION` for any other status.
- `CN` is left out when the attendee has no name.
  A `"` in it becomes `'`, and it is put in double quotes when it holds `;`, `:` or `,`.
- An event's alerts are its display alerts, then its sound alerts, then its email alerts, each in the order Calendar gives them:

```text
BEGIN:VALARM
ACTION:DISPLAY, or ACTION:AUDIO
[DESCRIPTION:<text>]
TRIGGER;VALUE=DATE-TIME:<UTC time>, or TRIGGER:[-]PT<minutes>M
END:VALARM
```

- An alert's `DESCRIPTION` is the event's summary, or `Event` when Calendar gives none.
  A sound alert has no `DESCRIPTION`.
- `TRIGGER` is a time when Calendar gives the alert a date, and otherwise its number of minutes, with a `-` for one before the start.

### Changes

Wanted and existing files are matched by key.

| Wanted | Existing | Change |
| --- | --- | --- |
| Yes | No | `+`: write it. |
| Yes | Yes, with a different time or size | `+`: write it. |
| Yes | Yes, with the same time and size | None. |
| No | Yes | `-`: delete it, with `-d` only. |

- A `+` change names the file as Calendar names it, and a `-` change as it is in `DEST`.
- A leftover `.ics.tmp` file is never wanted, so `-d` deletes it.

### Writing

- Each `+` change is printed, and then, unless `-n` is given, its folder is made, its content written to `<path>.tmp` in the same folder, given the wanted modification time, and moved into place.
- An interrupted run never leaves half a file under a wanted name.

### Deleting

- The `-` changes are held back until every other stage has succeeded.
  Only then is each one printed, and unless `-n` is given, its file is deleted, and then the folders that leaves empty, but never `DEST` itself.

## Output

- Standard output lists each change, one per line: `+` or `-`, a tab, and the path relative to `DEST`.
- All the `+` changes come before the `-` changes.
  Within each, they are in the order of their keys, compared byte by byte.
- A run that changes nothing prints nothing, so the tool suits a regular `launchd` job.
- A dry run prints exactly the lines a real run would.

## Exit status

- Zero when every stage succeeded.
- Non-zero when validation failed, Calendar could not be read, or a write or a delete failed.
- When reading Calendar or a write fails, the run stops before it deletes anything.

## Non-functional requirements

### Streaming

- The run is one pipeline, from Calendar to the writes.
  Calendar prints one JSON line per event as it goes, and each stage reads its input a record at a time.
- Sorting holds its input, but can spill to temporary storage.
- `DEST` is listed in full before the first write.

### Joining instead of lookups

- The wanted files are joined with the existing files by sorting both on their keys and merging them in one pass.
- No file is looked up one at a time.

### Incremental runs

- A file is taken to be unchanged when its modification time and size match, so a run with nothing new writes nothing.
- A file is written once per change, and moved into place by a rename on the same volume.

### Safety

- Calendar is only read.
- With `-d`, only `.ics` and `.ics.tmp` files are deleted, so other files in `DEST` are never touched.
- Deletes happen only after every other stage succeeded, so a failure part way never looks like deleted events.
- A run that reads no events at all, and fails nothing, deletes every `.ics` file with `-d`.

### Portability

- Runs on macOS only, under `/bin/bash` 3.2, using only tools that ship with macOS.
- Needs permission to control Calendar, and full access to Calendars, which macOS asks for on the first run.

## Limitations

- Subscribed calendars, and other calendars that can't be changed, such as ones shared read-only, are left out.
- The Scheduled Reminders calendar is found by its English name, so on a Mac in another language it is written.
- Repeating events are written in the Mac's time zone.
- Changes to one occurrence of a repeating event are lost.
- Attachments and travel time are left out.
- A file whose content changes but whose size and the event's modification date stay the same is not rewritten.
- File names that contain a tab or a newline in `DEST` are not supported.
