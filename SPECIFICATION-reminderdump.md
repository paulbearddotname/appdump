# reminderdump Specification

This document specifies what `reminderdump` does, and the qualities its design relies on.
It describes behaviour, not how any particular version is written.

## Purpose

`reminderdump` keeps a folder of iCalendar (`.ics`) files in step with Apple Reminders, one file for each incomplete reminder, in a folder per list.
Each run writes only what changed, and prints nothing when nothing did.

## Terms

- **List**: a list in Apple Reminders.
- **Destination**: the directory the files go in, `DEST`.
- **Reminder**: an incomplete reminder in a list.
  Completed reminders are left out.
- **Id**: Reminders' own id for a reminder, `x-apple-reminder://` and EventKit's `calendarItemIdentifier`.
- **UID**: a reminder's iCalendar UID, EventKit's `calendarItemExternalIdentifier`, as other apps and servers know it.
  A reminder with no UID in EventKit has its id as its UID, with its `x-apple-reminder://`.
- **Hash**: a 32-bit FNV-1a hash, as 8 lower-case hex digits, of the UTF-8 bytes of the reminder's UID.
  When a reminder's UID changes, so does its hash, and so its file's name.
- **Wanted file**: a file that should be in the destination, worked out from Reminders without writing anything.
- **Existing file**: a file in the destination, at any depth, whose name ends in `.ics` or `.ics.tmp`, and that isn't hidden or in a hidden directory.
- **Key**: a path with its ASCII letters in lower case, used to compare paths ignoring case, as APFS volumes usually do.

## Invocation

```text
reminderdump [-h] [-n] [-d] DEST
```

| Option | Effect |
| --- | --- |
| `-h` | Print the usage text to standard error and exit successfully. |
| `-n` | Dry run: print the changes a real run would make, and change nothing. |
| `-d` | Also delete existing files that are not wanted, including those of reminders that were completed. |
| `DEST` | The destination directory, which must already exist. |

`DEST` is never created, so that a backup drive that isn't mounted is an error rather than a new directory on the startup disk.

## Usage text

The usage text is exactly this, where `<version>` is the tool's version, as `X.Y.Z`.
Wherever the tool's name follows `Usage:`, or starts an example's command, it is the name the script was run as, without its directory.

```text
reminderdump version <version>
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
    reminderdump -d ~/Dumps/Reminders

Limitations:
  completed reminders are left out
  repeat rules are lost, so a repeating reminder is written once
  subtasks are written as separate reminders
  tags, sections, URLs, images and location alerts are left out
```

## Validation

Each failure prints a message to standard error and exits with a non-zero status, before anything is read or changed.

| Condition | Message |
| --- | --- |
| Unknown option, a missing or extra argument, or an empty `DEST` | the usage text |
| `DEST` is not a directory | `DEST is not a directory` |

## Behaviour

### Reading Reminders

- Reminders is read through its scripting interface, which launches it if it isn't running, and leaves it running.
- Each property is fetched for every incomplete reminder in a list at once, rather than one reminder at a time.
  The properties are the scripting interface's `id`, `name`, `body`, `creationDate`, `modificationDate`, `dueDate`, `alldayDueDate`, `remindMeDate`, `priority` and `flagged`.
- Each reminder's UID is read from EventKit, by its id, as Reminders' scripting interface gives only its id.
- EventKit asks for access to Reminders on the first run, and waits up to five minutes for an answer.
- If Reminders or EventKit can't be read, `Reminders can't be read. If access was refused, allow it in System Settings > Privacy & Security > Automation, and in Reminders` is printed on standard error, and the run fails.

### Wanted files

Each reminder gives one wanted file, named after its due date, title and hash:

| Due | File |
| --- | --- |
| At a time | `<list>/<YYYY-MM-DD HHMMSS> <title> <hash>.ics` |
| On a day | `<list>/<YYYY-MM-DD> <title> <hash>.ics` |
| Never | `<list>/<title> <hash>.ics` |

- A reminder is due on a day when it has an all-day due date, and either no other due date or the same one.
- Dates are in local time.
- Every file has the hash, as titles repeat.
- Lists with the same name share a folder.
- Names are made safe:
  - `/` and `:` become `-`, and control characters become a space.
  - Runs of spaces become one, and spaces and `.` are trimmed from the start, and spaces from the end, so that no file is hidden.
  - A title is then cut to 50 characters, counted as Unicode code points, and spaces trimmed from its end again, so that even a name of four-byte characters stays under the 255-byte limit.
  - A name that is left empty becomes `Untitled`.
  - Folder names are not cut.
- The wanted file's size is the size of its content in bytes, worked out without writing it.
- Its modification time is the reminder's modification date, or its creation date when it has none.
  A reminder with neither has the start of 1970, in UTC, for this and its `DTSTAMP`.

### Content

Each file is one `VCALENDAR` holding one `VTODO`, with lines ending in CRLF, and lines longer than 75 bytes folded without splitting a character:

| Property | Value |
| --- | --- |
| `VERSION`, `PRODID`, `CALSCALE` | `2.0`, `-//Paul Beard//reminderdump <version>//EN`, `GREGORIAN` |
| `X-WR-CALNAME` | The list's name |
| `UID` | The reminder's UID |
| `DTSTAMP` | The modification date, or the creation date, in UTC |
| `CREATED`, `LAST-MODIFIED` | The creation and modification dates, in UTC, when there are any |
| `SUMMARY`, `DESCRIPTION` | The title and notes, when not empty |
| `DUE` | A date for a reminder due on a day, otherwise a UTC time, when it is due |
| `STATUS` | `NEEDS-ACTION` |
| `PRIORITY` | The priority, when there is one |
| `X-APPLE-FLAGGED` | `TRUE`, when the reminder is flagged |
| `VALARM` | A `DISPLAY` alert at the reminder's remind-me time, in UTC, when it has one |

- Text values are escaped, and lines folded, as RFC 5545 requires.
- The same reminder always gives the same bytes: nothing in the file depends on when the run happened.

The lines are in exactly this order, as the file's size, which decides whether it is rewritten, depends on them.
Lines in brackets are left out when they have no value.

```text
BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//Paul Beard//reminderdump <version>//EN
CALSCALE:GREGORIAN
[X-WR-CALNAME:<text>]
BEGIN:VTODO
UID:<text>
DTSTAMP:<UTC time>
[CREATED:<UTC time>]
[LAST-MODIFIED:<UTC time>]
[SUMMARY:<text>]
[DESCRIPTION:<text>]
[DUE:<UTC time>, or DUE;VALUE=DATE:<date>]
STATUS:NEEDS-ACTION
[PRIORITY:<number>]
[X-APPLE-FLAGGED:TRUE]
[an alert]
END:VTODO
END:VCALENDAR
```

- A UTC time is `YYYYMMDDTHHMMSSZ`, and a date is `YYYYMMDD`, in local time.
  Fractions of a second are dropped.
- In a text value, marked `<text>`, a backslash, `;` and `,` get a backslash in front, and each line break, whether CRLF, CR or LF, becomes `\n`.
- A folded line is broken so that each line has as many characters as fit in 75 bytes, not counting the CRLF.
  Each line after the first starts with a space, which counts towards its 75 bytes.
- The list's name is as Reminders gives it, not made safe.
- `PRIORITY` is the number Reminders gives, and is left out when that is 0.
- An alert's `DESCRIPTION` is the reminder's title, or `Reminder` when Reminders gives none:

```text
BEGIN:VALARM
ACTION:DISPLAY
[DESCRIPTION:<text>]
TRIGGER;VALUE=DATE-TIME:<UTC time>
END:VALARM
```

### Changes

Wanted and existing files are matched by key.

| Wanted | Existing | Change |
| --- | --- | --- |
| Yes | No | `+`: write it. |
| Yes | Yes, with a different time or size | `+`: write it. |
| Yes | Yes, with the same time and size | None. |
| No | Yes | `-`: delete it, with `-d` only. |

- A reminder whose due date or title changes gets a new file name, so the new file is written, and with `-d`, the old one deleted.
- A `+` change names the file as Reminders names it, and a `-` change as it is in `DEST`.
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
- Non-zero when validation failed, Reminders could not be read, or a write or a delete failed.
- When reading Reminders or a write fails, the run stops before it deletes anything.

## Non-functional requirements

### Streaming

- The run is one pipeline, from Reminders to the writes.
  Reminders prints one JSON line per reminder as it goes, and each stage reads its input a record at a time.
- Sorting holds its input, but can spill to temporary storage.
- `DEST` is listed in full before the first write.

### Joining instead of lookups

- The wanted files are joined with the existing files by sorting both on their keys and merging them in one pass.
- No file is looked up one at a time.

### Incremental runs

- A file is taken to be unchanged when its modification time and size match, so a run with nothing new writes nothing.
- A file is written once per change, and moved into place by a rename on the same volume.

### Safety

- Reminders is only read.
- With `-d`, only `.ics` and `.ics.tmp` files are deleted, so other files in `DEST` are never touched.
- Deletes happen only after every other stage succeeded, so a failure part way never looks like deleted reminders.
- A run that reads no reminders at all, and fails nothing, deletes every `.ics` file with `-d`.

### Portability

- Runs on macOS only, under `/bin/bash` 3.2, using only tools that ship with macOS.
- Needs permission to control Reminders, and full access to Reminders, which macOS asks for on the first run.

## Limitations

- Completed reminders are left out.
- Repeat rules are lost, so a repeating reminder is written once.
- Subtasks are written as separate reminders.
- Tags, sections, URLs, images and location alerts are left out.
- A file whose content changes but whose size and the reminder's modification date stay the same is not rewritten.
- File names that contain a tab or a newline in `DEST` are not supported.
