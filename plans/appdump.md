# Plan: appdump repository

This plan covers what the four tools share: the repository, the command-line interface, how changes are found, written and pruned, and how the tools are tested.
Each tool has its own plan:

- [photodump](photodump.md) clones the photos and videos in Apple Photos into folders by album.
- [eventdump](eventdump.md) writes an `.ics` file for each event in Apple Calendar.
- [reminderdump](reminderdump.md) writes an `.ics` file for each incomplete reminder in Apple Reminders.
- [notedump](notedump.md) writes an HTML file for each note in Apple Notes.

## Target

- The tools only need to run on the current version of macOS (27).
- They run under macOS's `/bin/bash` 3.2, as the Bash Style Guide requires, so they use no bash 4 features.
- They use only tools that ship with macOS: `sqlite3`, `jq` (`/usr/bin/jq`), `osascript`, `cp`, `find`, `stat`, `sort`, `join`, `awk`, `touch`.

### Differences from the style guides

Because the tools are macOS-only, the plans depart from the Bash Style Guide in three places:

- No portability probes.
  The tools call `cp -c -p` (clonefile) and BSD `stat -f` directly, instead of defining wrapper functions, and assume that clonefile is supported.
- No container re-run in `test`.
  A Debian container has no Photos, Calendar, Reminders, Notes or `osascript`, so the re-run would test nothing useful.
- The tools read app data through embedded JavaScript for Automation (JXA) programs, passed to `osascript -l JavaScript` on stdin, or with `-e` when stdin is needed for something else.
  The guide doesn't cover this; the plans treat a JXA program like the guide's embedded perl: a quoted here-document, with values passed as arguments, never spliced into the program text.

## Repository

Following the Repository Style Guide, for a repository with several tools:

| File | Notes |
| --- | --- |
| `photodump`, `eventdump`, `reminderdump`, `notedump` | The tools |
| `photodump.1`, `eventdump.1`, `reminderdump.1`, `notedump.1` | Their man pages |
| `README.md` | Title `# App Dump`, one section per tool under `## Help` |
| `CHANGELOG.md` | One changelog for all four tools, which share a version |
| `SECURITY.md` | Generic, as the SECURITY Style Guide gives it |
| `LICENSE` | BSD 2-Clause, `Copyright (c) 2026 Paul Beard. All rights reserved.` |
| `Makefile` | `TOOLS = photodump eventdump reminderdump notedump` |
| `lint` | As in the Bash Style Guide |
| `test` | Runs `./lint`, then the tests on this machine |
| `.editorconfig`, `.gitattributes` | Exactly as in the Repository Style Guide |

- All four tools start at version 1.0.0 and are released together.
- Each tool is a single self-contained script.
  The small parts they share (name cleaning, the `join` of the two streams, applying the changes) are copied into each script rather than sourced, so that each installs as one file.
  Keep the copies identical, and change them together.
- The `README.md`'s `## Requirements` lists Full Disk Access for `photodump`, and the Automation permission for the other three (see Permissions below).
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
    eventdump -d ~/Backups/Calendar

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

Each item's file is named from a date and its title, with a short id added only when the name would clash:

```text
2026-12-05 093000 Dentist.ics
2026-12-25 Christmas Day.ics
2026-12-08 140000 Team meeting 3f9a0c12.ics
2026-12-08 140000 Team meeting 9b01e7d4.ics
```

- The date is `YYYY-mm-dd HHMMSS` (`%Y-%m-%d %H%M%S`) when the item has a time, and `YYYY-mm-dd` (`%Y-%m-%d`) when it only has a day, such as an all-day event.
  It is in local time, so that files sort in date order.
  Each tool's plan says which date it uses.
  An item with no date, such as a reminder with no due date, has no date in its name: `Buy stamps.ics`.
- `photodump` keeps each photo's original file name instead of a date and title, but follows the same rule for clashes (see its plan).
- The title is cleaned so that it is a safe file name:
  - Replace `/` and `:` with `-`, and tabs, newlines and other control characters with a space.
  - Collapse runs of spaces, and trim spaces and leading `.` from both ends, so that no file is hidden.
  - Cut it to 50 characters, so that even a name of four-byte characters stays under the 255-byte limit.
  - Use `Untitled` when nothing is left.

### Clashes

- When two or more items would get the same path, each of them gets a stable suffix before the extension: the first 8 hex digits of a 32-bit FNV-1a hash of the app's own id for the item, worked out in the JXA program.
  A hash, rather than the id itself, because app ids can be long and contain `/`, `@` or `:` (`x-coredata://.../ICNote/p123`, `abc@google.com`).
  `photodump` uses the first 8 characters of the photo's UUID instead, which is already random.
- Paths are compared without regard to case, because APFS volumes usually ignore case: `Dentist.ics` and `dentist.ics` clash.
- Clashes can only be found once every item has been read, so `jq` reads all the JSON lines at once (`--slurp`), groups them by lowercased path, and adds the suffix to every item in a group of more than one.
  The JSON lines hold no note bodies (see Reading the apps), so this stays small.
- The app's id never changes, so the suffix is stable.
  But a name gains its suffix when a second item with the same name appears, and loses it when the other goes.
  The file is then written under its new name, and, with `-d`, the old name is deleted.
- If two items in a group still have the same path after the suffix (the same id, or no id), the later ones, in the order the app lists them, get ` 2`, ` 3` before the extension, and a warning.
- Folder names (calendars, lists, note folders, albums) are cleaned the same way, without the date or the cut, and follow the same rule: if two folders at the same level clean to the same name, each gets the hash of its own id: `Calendar 1a2b3c4d`.

## Finding the changes

Every tool finds its changes the same way: by joining two tab-separated streams on the relative path, with `join`.
Nothing is written anywhere until the changes are known, and then only the files that changed are written, straight into `DEST`.
There is no staging directory: writing every item to disk on every run, only to find that most are unchanged, would be a lot of needless writes.

1. The wanted stream: one record per file that should be in `DEST`, made from the app, without writing anything.

   ```text
   PATH  SIZE  MTIME  SRC
   ```

   - `MTIME` is the item's modification time, in seconds since the epoch: for `photodump`, the library file's; for the others, the item's modification date in the app.
     Every file a tool writes is given this time with `touch -d` (in UTC, so that the hour repeated when clocks go back is never ambiguous) (or keeps it, with `cp -p`), so an unchanged item matches its file on every run.
   - `SIZE` is the size in bytes of the file the tool would write, when it is known without writing it:
     - `photodump`: the library file's size, from `stat -f`.
     - `eventdump` and `reminderdump`: `jq` builds each `.ics` text in memory anyway, so it gives its size in UTF-8 bytes with `utf8bytelength`, without writing it.
     - `notedump`: unknown, `-`, because finding it would mean fetching every note's body from Notes, which is the slow part (see its plan).
   - `SRC` says where the content comes from: the library file, for `photodump`; the item's position in the app's records, for the others.
   - An item that is in the app but can't be exported this run (a photo still in iCloud, a locked note) gets a record with `-` for its size and its time.
2. The existing stream: one record per file of the tool's own kind already in `DEST`, made with `find` and `stat -f`, skipping hidden files and directories, apart from the tool's own leftover temporary files (see Writing files).

   ```text
   PATH  SIZE  MTIME
   ```

3. Both are sorted with `LC_ALL=C sort -t $'\t' -k "${PATH_C:?},${PATH_C:?}"`, and joined with `LC_ALL=C join -t $'\t' -a 1 -a 2 -e -`, using the guide's `4<&0` pattern to give `join` both streams as pipes, with the wanted stream as file 1 (`/dev/fd/4`) and the existing stream as file 2.
   Each `*-files` function sorts its own output.
   Both `-a` options are given, so `join` reads both streams to the end, and no drain is needed:

   ```bash
   wanted-files |

   {
       existing-files |

       LC_ALL=C join -t $'\t' -a 1 -a 2 -e - -o "0,1.${SIZE_C:?},1.${MTIME_C:?},1.${SRC_C:?},2.${SIZE_C:?},2.${MTIME_C:?}" /dev/fd/4 -
   } 4<&0 |

   awk -F '\t' -v 'OFS=\t' -v "DELETE=${DELETE:?}" '...' |

   apply-changes
   ```

4. `awk` turns each joined record into a change:
   - Wanted, but not in `DEST`: `+`.
   - Wanted and in `DEST`, but the modification time differs, or the size is known and differs: `+`.
     A file is only taken to be unchanged when its time matches and, when the size is known, its size matches too.
     When the size isn't known, the modification time alone decides.
   - Wanted and in `DEST`, and matching: nothing.
   - In `DEST`, but not wanted: `-`, with `-d`; nothing without it.
   - Wanted but not exportable (`-` time): nothing, so its existing file is kept, even with `-d`; if there is no existing file either, nothing is written, and the tool has already warned.
5. `apply-changes` reads the changes with `IFS=$'\t' read -r`, prints each one to stdout, and, unless `-n`, makes it.
   Each tool's plan says how it writes a `+`: only those items' content is produced, and each is written once, into `DEST`.
   With `-d`, it then removes directories that the deletes left empty, but never `DEST` itself.

- Column indexes are named constants (`PATH_C`, `SIZE_C`, `MTIME_C`, `SRC_C`), as the guide requires.
- Only files of the tool's own kind are listed in the existing stream (`*.ics`, `*.html`, or the files under `photodump`'s two folders), so `-d` never deletes anything else.
- The tools write names without tabs or newlines, so the streams can't be split wrongly by their own files.
  A hand-added file in `DEST` whose name contains a newline could be misread; the README lists that as a limitation.
- If the app returns no items at all, but the existing stream isn't empty, `-d` refuses to delete anything, and the tool exits 1 with `no events read, not deleting`.
  This guards against a permission failure that looks like an empty calendar.
- If reading the app fails, the tool stops before the join, and `DEST` is untouched.

## Writing files

- When a tool writes a file, rather than cloning one with `cp -c -p`, it writes to a temporary file in the same directory, named `.<final name>.tmp` (`.2026-12-05 093000 Dentist.ics.tmp`), sets its time with `touch -d` (in UTC, so that the hour repeated when clocks go back is never ambiguous), then moves it into place with `mv -f`, so that an interrupted run never leaves half a file.
  That is one write per changed file; the `mv` only renames it.
  The temporary file is in the same directory, so the `mv` is a rename on the same volume, and replaces the old file in one step.
  A temporary file can be left behind by an interrupted run.
  With `-d`, the tool deletes these leftovers: the existing stream lists the tool's own temporary files (`.*.ics.tmp`, `.*.html.tmp`), which are never wanted, so each becomes a `-` change, printed, and shown by a dry run, like any other delete.
  They are deleted with `rm -f`, because a leftover may already have been replaced and renamed by this run's write of the same file.
  Without `-d`, a leftover stays until the next time that file is written, which overwrites it.
- This applies to `eventdump`, `reminderdump` and `notedump`; `photodump` only clones, as its plan describes.
- Output is deterministic: the same app data gives byte-identical files.
  For example, `DTSTAMP` in an `.ics` file is the item's modification date, not the time of the run.
- Because changes are found by size and time, a new version of a tool whose output differs only in content, not size, doesn't rewrite unchanged items.
  A release that changes the output says so in `CHANGELOG.md`, and suggests deleting `DEST`'s files to rewrite them.

## Reading the apps

- `eventdump`, `reminderdump` and `notedump` read through `osascript -l JavaScript`.
  JXA, rather than AppleScript, because it can print JSON, and fetch a property for every item in a list in one Apple Event (`calendar.events.summary()`), which is far faster than one event per item.
- The JXA program writes one JSON object per item to stdout as it goes, through `$.NSFileHandle.fileHandleWithStandardOutput`, rather than returning one large string at the end.
- The tool keeps the JSON lines in a shell variable, not a file, and pipes them to `jq` with `echo`, not a here-string, because bash 3.2 writes here-strings to a temporary file.
  `jq` reads them twice:
  1. To make the wanted stream (path, size, time, position), after finding clashes.
  2. For `eventdump` and `reminderdump`, after the join, to build the `.ics` text of only the items that changed, given their positions with `--argjson`.
     It prints three NUL-terminated fields per item (path, UTC time for `touch -d`, content), which a `while IFS= read -r -d ''` loop writes into `DEST`.
     The content is printed without its last line ending, because `echo` adds it.
     The `.ics` text is built by the same `jq` function in both passes, so the size in the wanted stream is the size of what is written.
- Dates leave the JXA program in two forms: seconds since the epoch, for times, and the local date (and time) already formatted for the file name.

### Alternatives considered

- EventKit, from a compiled Swift helper, would give more detail (time zones, detached occurrences of repeating events, recurring reminders, whether a calendar is subscribed).
  It's rejected for now, because it adds a build step, and a command-line tool asking for Calendar and Reminders access is fragile under the privacy system.
  It's the first thing to revisit if the limitations matter.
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
- The others need the Automation permission to control Calendar, Reminders or Notes.
  macOS asks on the first run.
  If it is refused, `osascript` fails with error -1743, which the tool reports as `Calendar access refused, allow it in System Settings > Privacy & Security > Automation` before exiting 1.
- Each of those apps is launched if it isn't running, and left running.

## Tests

`test` follows the Bash Style Guide's test script, without the container re-run:

- `set -e`, a `not ()` helper, a temporary directory removed by a trap, and `|| exit` after every `[[ ]]`.
- `photodump` is tested against a fixture library that the test builds: a `.photoslibrary` directory holding a `Photos.sqlite` made with `sqlite3`, with only the tables and columns the tool reads, and small files in `originals/` and `resources/renders/`.
- `eventdump`, `reminderdump` and `notedump` are tested with a stub `osascript`, first on `PATH`, that prints fixture JSON lines (and, for `notedump`, writes fixture bodies).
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
  - `-d` with no items read, which refuses.
  - A leftover `.<name>.tmp` file: kept without `-d`, and deleted with it; and a leftover beside a file that this run rewrites, which doesn't make the run fail.
- A separate `appdumptest`, run by hand, runs each tool against the real apps into a temporary directory, and checks the structure of the files it writes, and that Calendar can import one `.ics` file.
  It reads real data but changes nothing in the apps.

## Order of work

1. Repository files, `lint`, `Makefile`, `test` skeleton.
2. The shared parts (name cleaning, the join, applying changes), with their tests, in `eventdump`.
3. `eventdump`, then `reminderdump`, which reuses most of it.
4. `notedump`.
5. `photodump`, which shares the naming, the join and applying changes.
6. Man pages, `README.md`, `CHANGELOG.md`, `SECURITY.md`, then release 1.0.0 following the Repository Style Guide.
