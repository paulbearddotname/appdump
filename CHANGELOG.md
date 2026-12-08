# Changelog

All notable changes to photodump, eventdump, reminderdump, notedump and contactdump are listed here, newest first.

## Unreleased

### Changed

- `eventdump` needs full access to Calendars, as well as permission to control Calendar, and macOS asks for it on the first run.

### Fixed

- `eventdump` leaves out events that Calendar shows on no date, such as a repeating event whose every date was deleted.
  It used to write them, so old, deleted events filled `DEST`.
  Run `eventdump -d` to delete their files.

## 1.0.0 - 2026-12-08

### Added

- First release of `photodump`, `eventdump`, `reminderdump`, `notedump` and `contactdump`.
