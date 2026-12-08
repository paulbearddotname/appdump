# App Dump

`photodump`, `eventdump`, `reminderdump`, `notedump` and `contactdump` copy Apple Photos, Calendar, Reminders, Notes and Contacts into folders of ordinary files.

Each tool lists what should be in the destination folder, compares it with what is there by size and modification time, and writes only what changed.
A run that changes nothing prints nothing, so the tools suit a regular `launchd` job.
Each change is printed on stdout: `+` and the path for a file written, `-` and the path for a file deleted.
`-n` prints the changes without making them, and `-d` also deletes files for items that are gone.
Files are written to a temporary file in the same folder, then moved into place.

- `photodump` clones each original with `cp -c -p`, into a folder per album, so the copies take no extra space.
- `eventdump` and `reminderdump` write an iCalendar (`.ics`) file per event or incomplete reminder, named after its date and title.
  `eventdump` leaves out events that Calendar shows on no date, such as a repeating event whose every date was deleted.
- `notedump` writes each note's HTML as Notes gives it, and fetches the bodies of only the notes that changed.
- `contactdump` writes a vCard (`.vcf`) file per contact, as Contacts gives it, named after the contact.

![photodump: clone the original photos and videos in an Apple Photos library into a folder per album](photodump.svg)

![eventdump: write an iCalendar file for each event in Apple Calendar, in a folder per calendar](eventdump.svg)

![reminderdump: write an iCalendar file for each incomplete reminder in Apple Reminders, in a folder per list](reminderdump.svg)

![notedump: write an HTML file for each note in Apple Notes, in a folder per account and folder](notedump.svg)

![contactdump: write a vCard file for each contact in Apple Contacts](contactdump.svg)

## Website

https://paulbeard.name

## Requirements

- macOS 27
- bash 3.2 or later
- `jq` 1.7 or later, which macOS includes
- For `photodump`, Full Disk Access for the terminal (System Settings > Privacy & Security > Full Disk Access), and a destination on the same APFS volume as the Photos library
- For `eventdump`, `reminderdump`, `notedump` and `contactdump`, permission to control Calendar, Reminders, Notes or Contacts, which macOS asks for on the first run
- For `eventdump` and `reminderdump`, also full access to Calendars or Reminders, which macOS asks for on the first run

## Install

Install the tools, and their man pages:

```bash
sudo make install
```

Then `man photodump`, `man eventdump`, `man reminderdump`, `man notedump` and `man contactdump` show the manuals.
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
    photodump -d ~/Dumps/Photos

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
    eventdump -d ~/Dumps/Calendars

Limitations:
  subscribed calendars, and other calendars that can't be changed, are left out
  the Scheduled Reminders calendar is left out, by its English name, as reminderdump writes its reminders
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
    reminderdump -d ~/Dumps/Reminders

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
    notedump -d ~/Dumps/Notes

Limitations:
  locked notes are skipped unless they are unlocked in Notes
  attachments other than images are left out
  checklist items lose their ticks
```

### contactdump

```text
$ contactdump -h
contactdump version 1.0.0
Copyright (c) 2026 Paul Beard.
Website: paulbeard.name

contactdump writes a vCard (.vcf) file for each contact in Apple Contacts.

Usage: contactdump [-h] [-n] [-d] DEST

Options:
 -h   show this help
 -n   dry run: print the changes without making them
 -d   delete .vcf files in DEST for contacts that are no longer in Contacts
 DEST destination directory

Examples:
  Back up every contact, removing deleted contacts
    contactdump -d ~/Dumps/Contacts

Limitations:
  of contacts with the same name, only one is written, and the others are warned about
  groups are left out
  each vCard is written as Contacts gives it
```

## Files

- `photodump` writes a folder in `DEST` for each album, `DEST/Hidden` for hidden photos, and `DEST/No Album`, and with `-d`, deletes any file in a folder in `DEST` that the library doesn't account for, including files added by hand. Files directly in `DEST` are kept.
- `eventdump` and `reminderdump` write `.ics` files, and `notedump` writes `.html` files, in a folder per calendar, list or Notes folder.
- `contactdump` writes `.vcf` files directly in `DEST`.
- With `-d`, `eventdump`, `reminderdump`, `notedump` and `contactdump` delete any file of their kind in `DEST` that they didn't write, and leftover `<name>.tmp` files.

## Limitations

- `photodump`: `DEST` must be on the same APFS volume as the library.
- `photodump`: edited versions are left out; only originals are cloned.
- `photodump`: originals that are only in iCloud are skipped, and their existing clones are kept.
- `photodump`: iCloud Shared Albums are left out.
- `photodump`: when photos in a folder have the same name, ignoring case, only one is cloned, and the others are warned about on every run. A file in `DEST` is never replaced, so if the photo whose file it is goes, the file stays, and has to be deleted by hand.
- `eventdump`: subscribed calendars, and other calendars that can't be changed, such as ones shared with you read-only, are left out.
- `eventdump`: the Scheduled Reminders calendar is left out, as `reminderdump` writes its reminders. It is found by its English name, so on a Mac in another language it is written.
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
- `contactdump`: of contacts with the same name, ignoring case, only one is written, and the others are warned about on every run.
- `contactdump`: groups are left out.
- `contactdump`: each vCard is written as Contacts gives it, so what it holds, such as the photo, is up to Contacts.
- File names that contain a tab or a newline in `DEST` are not supported.

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## Security

See [SECURITY.md](SECURITY.md) to report a security problem.

## Test

```bash
./test
```

The tests run `./lint`, then each tool's own tests, every script named `<tool>test`, such as `./eventdumptest`, on this machine.
Each tool's tests can also be run on their own, without the lint: `./eventdumptest`.
They use a stub `osascript` and a fixture Photos library, so they don't read or change your own data, and don't need the apps.
They don't re-run in a container, because the tools need macOS.

## Licence

BSD 2-Clause licence. See [LICENSE](LICENSE).
