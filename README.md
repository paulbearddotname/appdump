# App Dump

`photodump`, `eventdump`, `reminderdump` and `notedump` copy Apple Photos, Calendar, Reminders and Notes into folders of ordinary files.

Each tool lists what should be in the destination folder, compares it with what is there by size and modification time, and writes only what changed.
A run that changes nothing prints nothing, so the tools suit a regular `launchd` job.
Each change is printed on stdout: `+` and the path for a file written, `-` and the path for a file deleted.
`-n` prints the changes without making them, and `-d` also deletes files for items that are gone.
Files are written to a temporary file in the same folder, then moved into place.

- `photodump` clones each original with `cp -c -p`, into a folder per album, so the copies take no extra space.
- `eventdump` and `reminderdump` write an iCalendar (`.ics`) file per event or incomplete reminder, named after its date and title.
- `notedump` writes each note's HTML as Notes gives it, and fetches the bodies of only the notes that changed.

## Website

https://paulbeard.name

## Requirements

- macOS 27
- bash 3.2 or later
- `jq` 1.7 or later, which macOS includes
- For `photodump`, Full Disk Access for the terminal (System Settings > Privacy & Security > Full Disk Access), and a destination on the same APFS volume as the Photos library
- For `eventdump`, `reminderdump` and `notedump`, permission to control Calendar, Reminders or Notes, which macOS asks for on the first run

## Install

Install the tools, and their man pages:

```bash
sudo make install
```

Then `man photodump`, `man eventdump`, `man reminderdump` and `man notedump` show the manuals.
To install somewhere other than `/usr/local`, set `PREFIX`: `make install PREFIX="${HOME:?}/.local"`.
To remove the tools and their man pages, run `sudo make uninstall`.

## Help

### photodump

```text
$ photodump -h
photodump version 1.0.0
Copyright (c) 2026 Paul Beard.
Website: paulbeard.name

photodump clones the original photos and videos in an Apple Photos library into a folder per album.

Usage: photodump [-h] [-n] [-d] [-L LIBRARY] DEST

Options:
 -h         show this help
 -n         dry run: print the changes without making them
 -d         delete files in DEST for photos that are no longer in the library
 -L LIBRARY Photos library (default: ~/Pictures/Photos Library.photoslibrary)
 DEST       destination directory

Examples:
  Clone the library into a folder, removing deleted photos
    photodump -d ~/Photos

Limitations:
  DEST must be on the same APFS volume as LIBRARY
  edited versions are left out, only originals are cloned
  originals that are only in iCloud are skipped
  iCloud Shared Albums are left out
```

### eventdump

```text
$ eventdump -h
eventdump version 1.0.0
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
    eventdump -d ~/Backups/Calendar

Limitations:
  subscribed calendars, and other calendars that can't be changed, are left out
  repeating events are written in the Mac's time zone
  changes to one occurrence of a repeating event are lost
  attachments and travel time are left out
```

### reminderdump

```text
$ reminderdump -h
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

### notedump

```text
$ notedump -h
notedump version 1.0.0
Copyright (c) 2026 Paul Beard.
Website: paulbeard.name

notedump writes an HTML file for each note in Apple Notes, in a folder per account and folder.

Usage: notedump [-h] [-n] [-d] DEST

Options:
 -h   show this help
 -n   dry run: print the changes without making them
 -d   delete .html files in DEST for notes that are no longer in Notes
 DEST destination directory

Examples:
  Back up every note, removing deleted notes
    notedump -d ~/Backups/Notes

Limitations:
  locked notes are skipped unless they are unlocked in Notes
  attachments other than images are left out
  checklist items lose their ticks
```

## Files

- `photodump` writes to `DEST/Albums` and `DEST/No Album`, and with `-d`, deletes any file in them that the library doesn't account for, including files added by hand.
- `eventdump` and `reminderdump` write `.ics` files, and `notedump` writes `.html` files, in a folder per calendar, list or Notes folder.
  With `-d`, they delete any file of that kind in `DEST` that they didn't write, and leftover `.<name>.tmp` files.

## Limitations

- `photodump`: `DEST` must be on the same APFS volume as the library.
- `photodump`: edited versions are left out; only originals are cloned.
- `photodump`: originals that are only in iCloud are skipped, and their existing clones are kept.
- `photodump`: iCloud Shared Albums are left out.
- `eventdump`: subscribed calendars, and other calendars that can't be changed, such as ones shared with you read-only, are left out.
- `eventdump`: repeating events are written in the Mac's time zone.
- `eventdump`: changes to one occurrence of a repeating event are lost.
- `eventdump`: attachments and travel time are left out.
- `reminderdump`: completed reminders are left out.
- `reminderdump`: repeat rules are lost, so a repeating reminder is written once.
- `reminderdump`: subtasks are written as separate reminders.
- `reminderdump`: tags, sections, URLs, images and location alerts are left out.
- `notedump`: locked notes are skipped unless they are unlocked in Notes, and their existing files are kept.
  An exported locked note is plain HTML, which the lock doesn't protect.
- `notedump`: attachments other than images are left out.
- `notedump`: checklist items lose their ticks.
- `notedump`: the Recently Deleted folder is recognised by its English name.
- File names that contain a tab or a newline in `DEST` are not supported.

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## Security

See [SECURITY.md](SECURITY.md) to report a security problem.

## Test

```bash
./test
```

The tests run `./lint` and then the tests on this machine.
They use a stub `osascript` and a fixture Photos library, so they don't read or change your own data, and don't need the apps.
They don't re-run in a container, because the tools need macOS.

## Licence

BSD 2-Clause licence. See [LICENSE](LICENSE).
