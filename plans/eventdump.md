# Plan: eventdump

`eventdump` writes an iCalendar (`.ics`) file for each event in Apple Calendar, in a folder per calendar.

Read [appdump.md](appdump.md) first: it covers the interface, output, naming, the `join` of the two streams, and the tests that all the tools share.

## Usage

```text
eventdump version 1.0.0
Copyright (c) 2026 Paul Beard.
Website: paulbeard.name

eventdump writes an iCalendar (.ics) file for each event in Apple Calendar, in a folder per calendar.
Subscribed calendars are left out.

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

Every calendar that isn't a subscription is exported; there is no option to choose calendars.

## Layout

```text
DEST/
    Home/
        2026-12-05 093000 Dentist 3f9a0c12.ics
        2026-12-25 Christmas Day 9b01e7d4.ics
    Work/
        2026-12-08 140000 Team meeting 1c2d3e4f.ics
```

- One folder per calendar, named after it by the shared cleaning rules.
  Two calendars with the same name, ignoring case (`Calendar` in iCloud and in Exchange, say), share a folder; every file in it has its own id.
- One file per event, named `<start> <title> <id>.ics`.
  - The start is the event's local start date and time, `YYYY-mm-dd HHMMSS`, or just its date, `YYYY-mm-dd`, for an all-day event.
    For a repeating event, it is the first occurrence.
  - The title is the event's summary.
  - The id is the hash of the event's iCalendar UID, from EventKit, as the shared plan describes, on every file, as titles and times repeat.
    A repeating event is one item with one `uid`, so it is one file.
- The existing stream lists only `*.ics` files, anywhere under `DEST`, so with `-d`, `eventdump` deletes nothing else.
  A calendar that is unsubscribed, or deleted, has its files deleted with `-d`.

## Subscribed calendars

Subscribed calendars are left out: they are copies of a feed published elsewhere, such as a sports fixture list, and can be subscribed to again.
This includes the built-in Birthdays, Holidays and Siri Suggestions calendars.

- Calendar's scripting interface has no "subscribed" property.
  The nearest is `writable`, which is false for subscribed calendars, but also for calendars shared with you read-only.
- Calendar's scripting dictionary on macOS 27 has no property for a calendar's type or subscription URL, and its database needs Full Disk Access, which `eventdump` shouldn't need.
  So `eventdump` leaves out calendars that aren't `writable`, and the help's limitations say that calendars that can't be changed, such as ones shared with you read-only, are left out too.

## Scheduled Reminders

Calendar shows reminders with a due date in a calendar called Scheduled Reminders, which `reminderdump` already writes, with more detail.
Through scripting it looks like any other calendar: it is `writable`, its `description` is empty, and its events have plain UUIDs and no `url`.
So `eventdump` leaves it out by its name.
On a Mac in another language the calendar has a translated name, and is written; the help's limitations say so.

## Reading Calendar

The JXA program, run with `osascript -l JavaScript -`:

1. Get every calendar's `name` and `writable`, and leave out the calendars that aren't `writable`.
   Calendar on macOS 27 has no `calendarIdentifier`, so calendars are known only by name, which is all the folder needs.
2. For each calendar, fetch each property for all its events at once (`cal.events.uid()`, `cal.events.summary()`, and so on), then print one JSON line per event, with its calendar's name:

| Property | iCalendar |
| --- | --- |
| `uid` | Calendar's own id, to find the event in EventKit, whose `calendarItemExternalIdentifier` is the `UID`, and the file's id |
| `summary` | `SUMMARY` |
| `startDate`, `endDate` | `DTSTART`, `DTEND` |
| `alldayEvent` | `VALUE=DATE` on `DTSTART` and `DTEND` |
| `location` | `LOCATION` |
| `description` | `DESCRIPTION` |
| `url` | `URL` |
| `status` | `STATUS` (`CONFIRMED`, `TENTATIVE`, `CANCELLED`; nothing for `none`) |
| `recurrence` | `RRULE` (Calendar already gives it in iCalendar form, `FREQ=WEEKLY;INTERVAL=1`) |
| `excludedDates` | `EXDATE` |
| `stampDate` | `DTSTAMP` and `LAST-MODIFIED`, and the file's modification time |
| `attendees` (`displayName`, `email`, `participationStatus`) | `ATTENDEE;CN=...;PARTSTAT=...:mailto:...` |
| display, sound and mail alarms (`triggerInterval`, `triggerDate`) | `VALARM` with `TRIGGER:-PT15M` or `TRIGGER;VALUE=DATE-TIME:...` |

- Fetching a property for every event at once is one Apple Event per property per calendar.
  Alarms and attendees are elements, not properties, so they are fetched per event, but only for events that have any (check `cal.events.attendees.length` in bulk first, if JXA allows; otherwise per event).
- The JXA program also gives each event its file-name date, `YYYY-mm-dd HHMMSS` or `YYYY-mm-dd`, in local time.
- Calendar's scripting interface also gives repeating events whose every date was deleted: Calendar keeps the event, with each deleted date in `excludedDates`, and shows it nowhere.
  So the program also asks EventKit, through JXA's Objective-C bridge (`ObjC.import('EventKit')`), which events Calendar shows on at least one date, and leaves out the rest.
  It searches every calendar from a day before the first start to five years after the last start or deleted date, three years at a time, as EventKit searches at most four.
  Calendar's `uid` is EventKit's `calendarItemIdentifier`, not the iCalendar UID, so the two match directly.
  The same search gives each event's iCalendar UID, `calendarItemExternalIdentifier`, which is what the file's `UID` is, so that other calendar apps and servers know the event.
  The file name's hash is of the UID too, so a file is renamed if its event's UID changes, such as when it moves to another calendar.
  Working the dates out from `recurrence` and `excludedDates` instead isn't reliable: Calendar's scripting gives some `UNTIL` and deleted dates a day off, and EventKit also hides some events that don't repeat.
  If access to Calendars is refused, the run fails, as if Calendar couldn't be read, so that `-d` never deletes everything.
- Implementation step: time a large calendar.
  If fetching every event is too slow, fetch the bulk properties first, then the per-event elements.

## Building the file

`jq` builds each file's text from its JSON line, with the shared iCalendar helpers, in memory.
It builds each event's text once, and the wanted record carries it, with its size, through the join; only the events that changed are written, straight into `DEST`, as the shared plan describes.
Nothing is written for an unchanged event.

```text
BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//Paul Beard//eventdump 1.0.0//EN
CALSCALE:GREGORIAN
X-WR-CALNAME:Home
BEGIN:VEVENT
UID:...
DTSTAMP:20261201T101500Z
LAST-MODIFIED:20261201T101500Z
DTSTART:20261205T093000Z
DTEND:20261205T100000Z
SUMMARY:Dentist
LOCATION:12 High Street\, Bath
END:VEVENT
END:VCALENDAR
```

### Times

- An all-day event uses `DTSTART;VALUE=DATE` and `DTEND;VALUE=DATE`, with `DTEND` the day after the last day, as iCalendar requires.
  Implementation step: check whether Calendar's `endDate` for an all-day event is already the next midnight, or the end of the last day.
- A one-off timed event uses UTC (`20261205T093000Z`), which is exact, and needs no time zone definition.
- A repeating timed event uses floating local time (`DTSTART:20261205T093000`, no `Z`), so that a weekly 09:30 meeting stays at 09:30 across a change to or from summer time.
  In UTC it would move by an hour for half the year.
  Floating time is valid iCalendar, but is read in the reader's own time zone; see Limitations.
- `EXDATE` values use the same form as `DTSTART`.

## Limitations

These expand on the help's `Limitations:`, for the README:

- Subscribed calendars are left out (see above).
- The Scheduled Reminders calendar is left out by its English name (see above).
- Calendar's scripting interface doesn't give an event's time zone.
  One-off events are exact; repeating events are written in the Mac's local time, so they are right as long as they are read in the same time zone.
- A changed occurrence of a repeating event (one meeting moved to Friday) isn't visible through scripting: the file holds the series, and the change is lost.
- Attachments, travel time, and the calendar's colour aren't exported.
- Events in calendars that are hidden or turned off in Calendar's accounts aren't visible to scripting.

## Tests

Following the shared plan, with a stub `osascript` printing fixture events:

- A timed event, an all-day event, a multi-day all-day event, and a repeating event with excluded dates.
- An event with commas, semicolons, backslashes and newlines in its title, location and notes.
- An event whose notes make a line longer than 75 bytes, in ASCII and in multi-byte characters: every line is at most 75 bytes, ends with CRLF, and no character is split.
- Two calendars with the same name, an empty calendar, and a subscribed calendar, which is left out.
- An event moved to another time: the old file is deleted with `-d`, and the new one written.
- An event whose details change but whose name doesn't: the file is rewritten, and its modification time is the event's.
