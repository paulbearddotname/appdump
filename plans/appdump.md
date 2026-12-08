# Plan: appdump repository

This plan covers what the five tools share: the repository, the command-line interface, how changes are found, written and pruned, and how the tools are tested.
Each tool has its own plan:

- [photodump](photodump.md) clones the photos and videos in Apple Photos into folders by album.
- [eventdump](eventdump.md) writes an `.ics` file for each event in Apple Calendar.
- [reminderdump](reminderdump.md) writes an `.ics` file for each incomplete reminder in Apple Reminders.
- [notedump](notedump.md) writes an HTML file for each note in Apple Notes.
- [contactdump](contactdump.md) writes a `.vcf` file for each contact in Apple Contacts.

## Target

- The tools only need to run on the current version of macOS (27).
- They run under macOS's `/bin/bash` 3.2, as the Bash Style Guide requires, so they use no bash 4 features.
- They use only tools that ship with macOS: `sqlite3`, `jq` (`/usr/bin/jq`), `osascript`, `cp`, `find`, `stat`, `sort`, `join`, `awk`, `touch`.

### Differences from the style guides

Because the tools are macOS-only, the plans depart from the Bash Style Guide in three places:

- No portability probes.
  The tools call `cp -c -p` (clonefile) and BSD `stat -f` directly, instead of defining wrapper functions, and assume that clonefile is supported.
- No container re-run in `test`.
  A Debian container has no Photos, Calendar, Reminders, Notes, Contacts or `osascript`, so the re-run would test nothing useful.
- The tools read app data through embedded JavaScript for Automation (JXA) programs, passed to `osascript -l JavaScript` on stdin, or with `-e` when stdin is needed for something else.
  The guide doesn't cover this; the plans treat a JXA program like the guide's embedded perl: a quoted here-document, with values passed as arguments, never spliced into the program text.

## Repository

Following the Repository Style Guide, for a repository with several tools:

| File | Notes |
| --- | --- |
| `photodump`, `eventdump`, `reminderdump`, `notedump`, `contactdump` | The tools |
| `photodump.1`, `eventdump.1`, `reminderdump.1`, `notedump.1`, `contactdump.1` | Their man pages |
| `README.md` | Title `# App Dump`, one section per tool under `## Help` |
| `CHANGELOG.md` | One changelog for all five tools, which share a version |
| `SECURITY.md` | Generic, as the SECURITY Style Guide gives it |
| `LICENSE` | BSD 2-Clause, `Copyright (c) 2026 Paul Beard. All rights reserved.` |
| `Makefile` | `TOOLS = photodump eventdump reminderdump notedump contactdump` |
| `lint` | As in the Bash Style Guide |
| `test` | Runs `./lint`, then every `<tool>test` script (`*?test`) |
| `photodumptest`, `eventdumptest`, `reminderdumptest`, `notedumptest`, `contactdumptest` | Each tool's tests, which can also be run on their own |
| `.editorconfig`, `.gitattributes` | Exactly as in the Repository Style Guide |

- All five tools start at version 1.0.0 and are released together.
- Each tool is a single self-contained script.
  The small parts they share (name cleaning, the `join` of the two streams, applying the changes) are copied into each script rather than sourced, so that each installs as one file.
  Keep the copies identical, and change them together.
- The `README.md`'s `## Requirements` lists Full Disk Access for `photodump`, and the Automation permission for the other four (see Permissions below).
- The `README.md`'s `## Limitations` and each man page's `BUGS` section use the same wording as the `Limitations:` in each tool's help.

## Command-line interface

Every tool takes the same options, so that they can be learned once:

```text
Usage: eventdump [-h] [-n] [-d] DEST

Options:
 -h   show this help
 -n   dry run: print the changes without making them
 -d   delete files in DEST for items that are no longer in Calendar
 DEST destination directory

Examples:
  Back up every calendar, removing deleted events
    eventdump -d ~/Dumps/Calendars

Limitations:
  subscribed calendars are left out
```

- `photodump` adds `-L LIBRARY`.
- The help ends with `Limitations:`, one short line per limitation, indented two spaces like `Examples:`, in the same plain, lowercase style as the option descriptions.
  Each tool's plan gives its list.
  The Bash Style Guide's `usage ()` has no such section; this is an addition, placed last so that the guide's order is otherwise unchanged.
- `DEST` is a positional argument rather than an option, because it's required, and the Bash Style Guide names required operands in CAPS after the options.
- `DEST` must already exist.
  The tools never create it, so that a backup drive that isn't mounted (`/Volumes/Backup`) is an error rather than a new directory on the startup disk.
- Arguments are checked as the Bash Style Guide shows: count, then non-empty, then that `DEST` is a directory.

## Output

- Stdout lists each change, one tab-separated record per file, with its path relative to `DEST`, using the guide's diff prefixes:
  - `+` for a file that is written, whether new or changed.
  - `-` for a file that is deleted.
- A run that changes nothing prints nothing, so the tools are quiet under `cron` or `launchd`.
  No tool prints a summary or counts at the end.
- A dry run (`-n`) prints exactly the records a real run would, and changes nothing in `DEST`.
- Warnings, such as a photo whose original isn't downloaded or a locked note, go to stderr, one per item, and don't change the exit status.
- The exit status is non-zero if reading the app fails, or any write or delete fails.

## File names

Each item's file is named from a date and its title.
An `.ics` file always ends with a short id; a note, a photo and a folder get one only when another has the same name:

```text
2026-12-05 093000 Dentist 3f9a0c12.ics
2026-12-25 Christmas Day 9b01e7d4.ics
2026-12-08 140000 Team meeting.html
```

- The date is `YYYY-mm-dd HHMMSS` (`%Y-%m-%d %H%M%S`) when the item has a time, and `YYYY-mm-dd` (`%Y-%m-%d`) when it only has a day, such as an all-day event.
  It is in local time, so that files sort in date order.
  Each tool's plan says which date it uses.
  An item with no date, such as a reminder with no due date, has no date in its name: `Buy stamps 1c2d3e4f.ics`.
- `photodump` keeps each photo's original file name instead of a date and title (see its plan).
- The title is cleaned so that it is a safe file name:
  - Replace `/` and `:` with `-`, and tabs, newlines and other control characters with a space.
  - Collapse runs of spaces, and trim spaces and leading `.` from both ends, so that no file is hidden.
  - Cut it to 50 characters, so that even a name of four-byte characters stays under the 255-byte limit.
  - Use `Untitled` when nothing is left.
- `jq` (or SQL, for `photodump`) gives only the cleaned parts of a path: folder names, the date, the title, the ids, and whether a name is shared.
  The one exception is `notedump`'s folder path, which `jq` joins, as a note can be any number of folders deep.
  The shell joins them into the path.

### Ids and shared names

- The id is the first 8 hex digits of a 32-bit FNV-1a hash of the app's own id for the item, worked out in the JXA program.
  A hash, rather than the id itself, because app ids can be long and contain `/`, `@` or `:` (`x-coredata://.../ICNote/p123`, `abc@google.com`, or an Exchange id of over 100 characters).
  `photodump` uses the photo's UUID, which is short and safe.
  The app's id never changes, so the suffix is stable.
- `eventdump` and `reminderdump` always add the item's id: titles and times repeat, such as a weekly meeting, and the id keeps every file apart without having to find the clashes first.
- `contactdump` never adds an id: a contact's file is named after the contact alone, and contacts with the same name are warned about, as `photodump`'s are.
- `notedump` adds a note's id when another note in its folder has the same creation time and title.
  The JXA program finds these, a folder at a time, and marks each note as shared or not, so that no stage has to hold every note to find clashes.
  Names are compared ignoring case, because APFS volumes usually ignore case: `Dentist` and `dentist` clash.
  The comparison is on the app's names, before cleaning, so two names that are only the same once cleaned ("A/B" and "A-B") aren't seen as shared, and end up as one file; that is rare enough not to handle.
- Folders never get an id.
  Calendars, lists, albums or Notes folders with the same name, ignoring case (two calendars called `Calendar`, in iCloud and Exchange, say), share one folder.
  For `eventdump` and `reminderdump`, every file in it still has its own id.
  For `notedump`, two notes in same-named folders, with the same creation time and title, would share a file, as their notes are compared only within their own folder in Notes; that is rare enough not to handle.
- A name gains its id when a second item with the same name appears, and loses it when the other goes.
  The file is then written under its new name, and, with `-d`, the old name is deleted.

## Finding the changes

Every tool finds its changes the same way: by joining two tab-separated streams on the relative path, ignoring case, with `join`.
The stages are one pipeline, streamed from the app to the writes, with no stage's output held in a shell variable, so the tools aren't limited by how much bash can hold.
There is no staging directory: writing every item to disk on every run, only to find that most are unchanged, would be a lot of needless writes.

1. The wanted stream: one record per file that should be in `DEST`, made from the app, without writing anything.

   ```text
   KEY  PATH  SIZE  MTIME  SRC
   ```

   - `KEY` is the path with its ASCII letters in lower case, from `awk`'s `tolower` in the C locale.
     APFS volumes usually ignore case, but `join` doesn't have an option to, so the streams are joined on the key.
     Without it, an item whose name changes only in case (`Foo` to `foo`) would be written over its old file, which `-d` would then delete as no longer wanted.

   - `MTIME` is the item's modification time, in seconds since the epoch: for `photodump`, the library file's; for the others, the item's modification date in the app.
     Every file a tool writes is given this time with `touch -d` (in UTC, so that the hour repeated when clocks go back is never ambiguous) (or keeps it, with `cp -p`), so an unchanged item matches its file on every run.
   - `SIZE` is the size in bytes of the file the tool would write, when it is known without writing it:
     - `photodump`: the library file's size, from `stat -f`.
     - `eventdump` and `reminderdump`: `jq` builds each `.ics` text in memory anyway, so it gives its size in UTF-8 bytes with `utf8bytelength`, without writing it.
     - `contactdump`: the same, for the vCard text Contacts gives.
     - `notedump`: unknown, `-`, because finding it would mean fetching every note's body from Notes, which is the slow part (see its plan).
   - `SRC` says where the content comes from: the library file, for `photodump`; the `.ics` or vCard text itself, as a JSON string on one line, for `eventdump`, `reminderdump` and `contactdump`; the note's id, for `notedump`.
   - An item that is in the app but can't be exported this run (a photo still in iCloud) gets a record with `-` for its size and its time.
2. The existing stream: one record per file of the tool's own kind already in `DEST`, made with `find` and `stat -f`, skipping hidden files and directories, and including the tool's own leftover temporary files (see Writing files).

   ```text
   KEY  PATH  SIZE  MTIME
   ```

3. Both are sorted with `LC_ALL=C sort -t $'\t' -k "${KEY_C:?},${KEY_C:?}"`, and joined with `LC_ALL=C join -t $'\t' -a 1 -a 2 -e -`, using the guide's `4<&0` pattern to give `join` both streams as pipes, with the wanted stream as file 1 (`/dev/fd/4`) and the existing stream as file 2.
   Both `-a` options are given, so `join` reads both streams to the end, and no drain is needed.
   `sort` reads all its input before it prints anything, so `find` has listed `DEST` before the first write.
4. A `while read` loop turns each joined record into a change:
   - Wanted, but not in `DEST`: `+`.
   - Wanted and in `DEST`, but the modification time differs, or the size is known and differs: `+`.
     A file is only taken to be unchanged when its time matches and, when the size is known, its size matches too.
     When the size isn't known, the modification time alone decides.
   - Wanted and in `DEST`, and matching: nothing.
   - In `DEST`, but not wanted: `-`, with `-d`; nothing without it.
     A `+` names the file as the app names it, and a `-` as it is in `DEST`.
   - Wanted but not exportable (`-` time): nothing, so its existing file is kept, even with `-d`; if there is no existing file either, nothing is written, and the tool has already warned.
5. The `+` changes go on down the pipeline, to the stage that writes them, which prints each one, and unless `-n`, writes it.
   Each tool's plan says how it writes a `+`.
6. The `-` changes go to fd 3, which is a file in a temporary directory, made with `mktemp -d` and removed by `_trap` on `EXIT`.
   Only once the whole pipeline has succeeded does the tool read that file, print each `-` change, and unless `-n`, delete the files, and then the directories that left empty, but never `DEST` itself.

```bash
read-calendar |

jq -r "${EVENTS_JQ:?}" |

event-files |

add-key |

LC_ALL=C sort -t $'\t' -k "${KEY_C:?},${KEY_C:?}" |

find-changes ics 3>"${T:?}/deletes" |

change-contents |

write-files

delete-files <"${T:?}/deletes"
```

- Deleting last is what makes streaming safe.
  If the app stops answering part way through, the wanted stream is incomplete, and the items it is missing would look deleted.
  But the failure fails the pipeline, so `set -e` and `pipefail` stop the tool before it deletes anything.
  The files it has already written are correct, as far as they go.
- A run that reads no items at all, and fails no stage, deletes every file of its kind with `-d`.
  There is no check for this: a permission failure makes `osascript` fail, which stops the run.
- Column indexes are named constants (`KEY_C`, `PATH_C`, `SIZE_C`, `MTIME_C`, `SRC_C`), as the guide requires.
- Only files of the tool's own kind are listed in the existing stream (`*.ics`, `*.html`, or the files under `photodump`'s two folders), so `-d` never deletes anything else.
- The tools write names without tabs or newlines, so the streams can't be split wrongly by their own files.
  A hand-added file in `DEST` whose name contains a newline could be misread; the README lists that as a limitation.

## Writing files

- When a tool writes a file, rather than cloning one with `cp -c -p`, it writes to a temporary file in the same directory, named `<final name>.tmp` (`2026-12-05 093000 Dentist.ics.tmp`), sets its time with `touch -d` (in UTC, so that the hour repeated when clocks go back is never ambiguous), then moves it into place with `mv -f`, so that an interrupted run never leaves half a file.
  That is one write per changed file; the `mv` only renames it.
  The temporary file is in the same directory, so the `mv` is a rename on the same volume, and replaces the old file in one step.
  A temporary file can be left behind by an interrupted run.
  With `-d`, the tool deletes these leftovers: the existing stream lists the tool's own temporary files (`*.ics.tmp`, `*.html.tmp`, `*.vcf.tmp`), which are never wanted, so each becomes a `-` change, printed, and shown by a dry run, like any other delete.
  They are deleted with `rm -f`, because a leftover may already have been replaced and renamed by this run's write of the same file.
  Without `-d`, a leftover stays until the next time that file is written, which overwrites it.
- This applies to `eventdump`, `reminderdump`, `notedump` and `contactdump`; `photodump` only clones, as its plan describes.
- Output is deterministic: the same app data gives byte-identical files.
  For example, `DTSTAMP` in an `.ics` file is the item's modification date, not the time of the run.
- Because changes are found by size and time, a new version of a tool whose output differs only in content, not size, doesn't rewrite unchanged items.
  A release that changes the output says so in `CHANGELOG.md`, and suggests deleting `DEST`'s files to rewrite them.

## Reading the apps

- `eventdump`, `reminderdump`, `notedump` and `contactdump` read through `osascript -l JavaScript`.
  JXA, rather than AppleScript, because it can print JSON, and fetch a property for every item in a list in one Apple Event (`calendar.events.summary()`), which is far faster than one event per item.
- The JXA program writes one JSON object per item to stdout as it goes, through `$.NSFileHandle.fileHandleWithStandardOutput`, rather than returning one large string at the end.
- The JSON lines go straight into `jq`, which reads one at a time, without `--slurp`, and prints the cleaned parts of each wanted record.
  A shell loop joins them into the record's path.
- For `eventdump`, `reminderdump` and `contactdump`, each wanted record carries its `.ics` or vCard text as a JSON string, so the text is built once.
  After the join, a second `jq` turns each `+` change into three NUL-terminated fields (path, UTC time for `touch -d`, content), which a `while IFS= read -r -d ''` loop writes into `DEST`.
  The content is written with `printf '%s'`, which adds nothing to it.
- Dates leave the JXA program in two forms: seconds since the epoch, for times, and the local date (and time) already formatted for the file name.

### Alternatives considered

- EventKit, from a compiled Swift helper, would give more detail (time zones, detached occurrences of repeating events, recurring reminders, whether a calendar is subscribed).
  It's rejected for now, because it adds a build step, and a command-line tool asking for Calendar and Reminders access is fragile under the privacy system.
  It's the first thing to revisit if the limitations matter.
  `eventdump` and `reminderdump` do use EventKit, through JXA's Objective-C bridge, with no build step, but only for iCalendar UIDs, and to leave out events that Calendar shows nowhere.
- The apps' own SQLite stores (`~/Library/Group Containers/group.com.apple.calendar`, `group.com.apple.reminders`, `group.com.apple.notes`) are undocumented, change between macOS versions, and store notes as compressed protobufs.
  `photodump` reads the Photos database only because that is the only way to reach the original files to clone them.

## iCalendar output

`eventdump` and `reminderdump` share one `jq` module of helpers, copied into each script:

- `ics_text`: escape `\`, `;`, `,` and newlines in TEXT values, as RFC 5545 requires.
- `ics_fold`: fold lines longer than 75 bytes, counting UTF-8 bytes per character so that no character is split.
- `ics_utc`: format epoch seconds as `20261205T093000Z`.
- `ics_date`: format a local date as `20261205`, for `VALUE=DATE`.
- Lines end with CRLF.
- Each file is one `VCALENDAR` with `VERSION:2.0`, `PRODID:-//Paul Beard//<tool> 1.0.0//EN`, `CALSCALE:GREGORIAN`, and one component.

## Permissions

- `photodump` needs Full Disk Access for the terminal app (or whatever runs it), because the Photos library is protected.
  Without it, the copy of the database fails with `Operation not permitted`; the tool reports `LIBRARY can't be read, give the terminal Full Disk Access` and exits 1.
- The others need the Automation permission to control Calendar, Reminders, Notes or Contacts.
  macOS asks on the first run.
  If it is refused, `osascript` fails with error -1743, which the tool reports as `Calendar access refused, allow it in System Settings > Privacy & Security > Automation` before exiting 1.
- `eventdump` and `reminderdump` also need full access to Calendars or Reminders, for EventKit, which macOS asks for on the first run.
- Each of those apps is launched if it isn't running, and left running.

## Tests

`test` runs `./lint`, then each tool's own tests, in a script named `<tool>test`, as the Repository Style Guide names a tool's own tests.
Each of those follows the Bash Style Guide's test script, without the lint and the container re-run:

- `set -e`, a `not ()` helper, a temporary directory removed by a trap, and `|| exit` after every `[[ ]]`.
- `photodump` is tested against a fixture library that the test builds: a `.photoslibrary` directory holding a `Photos.sqlite` made with `sqlite3`, with only the tables and columns the tool reads, and small files in `originals/` and `resources/renders/`.
- `eventdump`, `reminderdump`, `notedump` and `contactdump` are tested with a stub `osascript`, first on `PATH`, that prints fixture JSON lines (and, for `notedump`, writes fixture bodies).
  This tests everything except the JXA programs.
- Each tool is tested for:
  - A missing or empty `DEST`, and too many arguments.
  - Awkward titles: `/`, `:`, a leading `-` or `.`, newlines, emoji, a 300-character title, an empty title.
  - Two items with the same date and title, and two whose names differ only in case: both get the suffix.
    When one of them is deleted, the other loses its suffix, and with `-d` the suffixed file is deleted.
  - Both date forms in file names: with a time, and with only a day.
  - A dry run, which prints the changes and leaves `DEST` unchanged.
  - A second run, which prints nothing.
  - A file in `DEST` with the right size but a different time, and one with the right time but a different size: both are rewritten.
    For `notedump`, whose sizes aren't known, a file with the right time but a different size is left alone.
  - A removed item, which is kept without `-d` and deleted with it; and a foreign file in `DEST`, which is never deleted.
  - The app failing part way through with `-d`, which deletes nothing; and `-d` with no items read, which deletes every file of the tool's kind, and nothing else.
  - A leftover `<name>.tmp` file: kept without `-d`, and deleted with it; and a leftover beside a file that this run rewrites, which doesn't make the run fail.
- A separate `appdumptest`, run by hand, runs each tool against the real apps into a temporary directory, and checks the structure of the files it writes, and that Calendar can import one `.ics` file.
  It reads real data but changes nothing in the apps.

## Order of work

1. Repository files, `lint`, `Makefile`, `test` skeleton.
2. The shared parts (name cleaning, the join, applying changes), with their tests, in `eventdump`.
3. `eventdump`, then `reminderdump`, which reuses most of it.
4. `notedump`.
5. `contactdump`, which reuses most of `eventdump`.
6. `photodump`, which shares the naming, the join and applying changes.
7. Man pages, `README.md`, `CHANGELOG.md`, `SECURITY.md`, then release 1.0.0 following the Repository Style Guide.
