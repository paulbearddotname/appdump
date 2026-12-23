# notedump Specification

This document specifies what `notedump` does, and the qualities its design relies on.
It describes behaviour, not how any particular version is written.

## Purpose

`notedump` keeps a folder of HTML files in step with Apple Notes, one file for each note, in a folder per account and Notes folder.
Each run fetches and writes only the notes that changed, and prints nothing when nothing did.

## Terms

- **Account**: an account in Apple Notes, such as iCloud or On My Mac.
- **Folder**: a folder in an account, at any depth.
  The Recently Deleted folder, and the folders in it, are left out.
- **Destination**: the directory the files go in, `DEST`.
- **Note**: a note in a folder.
- **Body**: a note's HTML, as Notes gives it.
- **Hash**: a 32-bit FNV-1a hash, as 8 lower-case hex digits, of the UTF-8 bytes of the note's id.
  A note's id never changes, so neither does its hash.
- **Wanted file**: a file that should be in the destination, worked out from Notes without fetching any body.
- **Existing file**: a file in the destination, at any depth, whose name ends in `.html` or `.html.tmp`, and that isn't hidden or in a hidden directory.
- **Key**: a path with its ASCII letters in lower case, used to compare paths ignoring case, as APFS volumes usually do.

## Invocation

```text
notedump [-h] [-n] [-d] DEST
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
notedump version <version>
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

## Validation

Each failure prints a message to standard error and exits with a non-zero status, before anything is read or changed.

| Condition | Message |
| --- | --- |
| Unknown option, a missing or extra argument, or an empty `DEST` | the usage text |
| `DEST` is not a directory | `DEST is not a directory` |

## Behaviour

### Reading Notes

- Notes is read through its scripting interface, which launches it if it isn't running, and leaves it running.
- Every folder of every account is found, with the folders from its account down to it.
- Each note's id, title, creation date and modification date are fetched for every note in a folder at once, rather than one note at a time.
  Bodies are not fetched at this stage, as fetching them is the slow part.
- If Notes can't be read, `Notes can't be read. If access was refused, allow it in System Settings > Privacy & Security > Automation` is printed on standard error, and the run fails.

### Wanted files

Each note gives one wanted file: `<account>/<folder>/…/<title>.html`.

- The folders run from the account down to the note's own folder, so a note in a nested folder is as deep as it is in Notes.
- The title is the note's name.
- When another note in the same Notes folder has the same title, ignoring case, the hash is added: `<title> <hash>.html`.
  The titles are compared as they are in the file names, made safe and cut, as below.
  A note gains its hash when such a note appears, and loses it when the other goes.
- Folders with the same name share a folder.
- Names are made safe:
  - `/` and `:` become `-`, and control characters become a space.
  - Runs of spaces become one, and spaces and `.` are trimmed from the start, and spaces from the end, so that no file is hidden.
  - A title is then cut to 50 characters, counted as Unicode code points, and spaces trimmed from its end again, so that even a name of four-byte characters stays under the 255-byte limit.
  - A name that is left empty becomes `Untitled`.
  - Folder names are not cut.
- A wanted file's size is not known, as it would mean fetching the body.
- Its modification time is the note's modification date, or its creation date when it has none.

### Changes

Wanted and existing files are matched by key.

| Wanted | Existing | Change |
| --- | --- | --- |
| Yes | No | `+`: write it. |
| Yes | Yes, with a different time | `+`: write it. |
| Yes | Yes, with the same time | None, whatever its size. |
| No | Yes | `-`: delete it, with `-d` only. |

- A `+` change names the file as Notes names it, and a `-` change as it is in `DEST`.
- A leftover `.html.tmp` file is never wanted, so `-d` deletes it.

### Writing

Each `+` change is printed, and then, unless `-n` is given:

1. Its folder is made.
2. The note's body is fetched from Notes, one note at a time, and written to `<path>.tmp` in the same folder, exactly as Notes gives it.
3. If the note is locked, and Notes gives no body, `<path> is locked` is printed on standard error, nothing is written, and any existing file is kept.
4. Otherwise, the temporary file is given the note's modification time, and moved into place.

- If a body can't be fetched, `<path> can't be read` is printed on standard error, and the run goes on to the next note, but fails at the end.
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
- A locked note that changed is printed as a `+` change on every run, as its file is never brought up to date.

## Exit status

- Zero when every stage succeeded.
- Non-zero when validation failed, Notes could not be read, a body could not be fetched, or a write or a delete failed.
- When reading Notes, fetching a body or a write fails, the run stops before it deletes anything.
- A locked note is not a failure.

## Non-functional requirements

### Streaming

- The run is one pipeline, from Notes to the writes.
  Notes prints one JSON line per note as it goes, and each stage reads its input a record at a time.
- Sorting holds its input, but can spill to temporary storage.
- `DEST` is listed in full before the first write.

### Joining instead of lookups

- The wanted files are joined with the existing files by sorting both on their keys and merging them in one pass.
- Whether a note's name is shared is worked out a folder at a time, so no stage holds every note.

### Incremental runs

- A file is taken to be unchanged when its modification time matches, so a run with nothing new fetches no bodies and writes nothing.
- Only the bodies of notes that changed are fetched.

### Safety

- Notes is only read.
- With `-d`, only `.html` and `.html.tmp` files are deleted, so other files in `DEST` are never touched.
- Deletes happen only after every other stage succeeded, so a failure part way never looks like deleted notes.
- A run that reads no notes at all, and fails nothing, deletes every `.html` file with `-d`.

### Portability

- Runs on macOS only, under `/bin/bash` 3.2, using only tools that ship with macOS.
- Needs permission to control Notes, which macOS asks for on the first run.

## Limitations

- Locked notes are skipped unless they are unlocked in Notes, and their existing files are kept.
  An exported locked note is plain HTML, which the lock doesn't protect.
- Attachments other than images are left out.
- Checklist items lose their ticks.
- The Recently Deleted folder is recognised by its English name.
- Two notes with the same title, in different folders with the same name, share a file.
- File names that contain a tab or a newline in `DEST` are not supported.
