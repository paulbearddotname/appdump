# Changelog

All notable changes to photodump, eventdump, reminderdump, notedump and contactdump are listed here, newest first.

## Unreleased

### Fixed

- `notedump` gives notes in a folder a hash in their names when their titles are only the same once made safe and cut to 50 characters.
  They used to share a file, overwriting each other on every run.

## 3.0.0 - 2026-12-08

### Changed

- `photodump` puts a photo's title, when it has one in Photos, in front of its file name: `Sunset IMG_0001.HEIC`, unless the name already starts with the title and a space.
  Every photo with a title is renamed: run `photodump -d` to delete the old files.

## 2.0.0 - 2026-12-08

### Changed

- `notedump` names each file after the note's title alone, without the date it was created: `Shopping list.html`.
  A note gets a hash in its name when another note in its folder has the same title, ignoring case.
  Every file is renamed: run `notedump -d` to delete the old ones.

## 1.0.1 - 2026-12-08

### Changed

- `eventdump` needs full access to Calendars, as well as permission to control Calendar, and macOS asks for it on the first run.
- `reminderdump` needs full access to Reminders, as well as permission to control Reminders, and macOS asks for it on the first run.

### Fixed

- `eventdump` leaves out events that Calendar shows on no date, such as a repeating event whose every date was deleted.
  It used to write them, so old, deleted events filled `DEST`.
  Run `eventdump -d` to delete their files.
- `eventdump` writes each event's iCalendar UID in `UID`, as other calendar apps and servers know it.
  It used to write Calendar's own id for the event.
  The hash in each file's name is of the UID too, so every file is renamed: run `eventdump -d` to delete the old ones.
- `reminderdump` writes each reminder's iCalendar UID in `UID`, as other apps and servers know it.
  It used to write Reminders' own id, `x-apple-reminder://...`.
  The hash in each file's name is of the UID too, so every file is renamed: run `reminderdump -d` to delete the old ones.

## 1.0.0 - 2026-12-08

### Added

- First release of `photodump`, `eventdump`, `reminderdump`, `notedump` and `contactdump`.
