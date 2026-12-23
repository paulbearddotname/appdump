# photodump Specification

This document specifies what `photodump` does, and the qualities its design relies on.
It describes behaviour, not how any particular version is written.

## Purpose

`photodump` keeps a folder of ordinary files in step with an Apple Photos library.
Each original photo and video is cloned into a folder named after each album it is in, so the copies take no extra space.
Each run writes only what changed, and prints nothing when nothing did.

## Terms

- **Library**: an Apple Photos library, a directory holding `database/Photos.sqlite` and the original files under `originals`.
  By default, `~/Pictures/Photos Library.photoslibrary`.
- **Destination**: the directory the clones go in, `DEST`.
- **Asset**: a photo or video in the library, with a UUID, an original file name, and its file under `originals`.
- **Album**: an album the user made in Photos.
  Folders, smart albums and iCloud Shared Albums are not albums here.
- **Live Photo**: an asset whose photo has a video beside it in the library, stored as `<UUID>_3.mov`.
- **Wanted file**: a file that should be in the destination, worked out from the library without writing anything.
- **Existing file**: a regular file already in a folder in the destination.
- **Key**: a path with its ASCII letters in lower case, used to compare paths ignoring case, as APFS volumes usually do.

## Invocation

```text
photodump [-h] [-n] [-d] [-L LIBRARY] DEST
```

| Option | Effect |
| --- | --- |
| `-h` | Print the usage text to standard error and exit successfully. |
| `-n` | Dry run: print the changes a real run would make, and change nothing. |
| `-d` | Also delete existing files that are not wanted. |
| `-L LIBRARY` | Read this library instead of the default. |
| `DEST` | The destination directory, which must already exist. |

`DEST` is never created, so that a backup drive that isn't mounted is an error rather than a new directory on the startup disk.

## Usage text

The usage text is exactly this, where `<version>` is the tool's version, as `X.Y.Z`.
Wherever the tool's name follows `Usage:`, or starts an example's command, it is the name the script was run as, without its directory.

```text
photodump version <version>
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

## Validation

Each failure prints a message to standard error and exits with a non-zero status, before anything is read or changed.

| Condition | Message |
| --- | --- |
| Unknown option, a missing or extra argument, an empty `DEST` or an empty `LIBRARY` | the usage text |
| `DEST` is not a directory | `DEST is not a directory` |
| `LIBRARY` is not a directory | `LIBRARY is not a Photos library` |
| `LIBRARY` can't be listed | `LIBRARY can't be read, give the terminal Full Disk Access` |
| `LIBRARY` has no `database/Photos.sqlite` | `LIBRARY is not a Photos library` |
| `DEST` is `LIBRARY`, or inside it, after resolving symbolic links | `DEST is inside LIBRARY` |
| `LIBRARY` is inside `DEST`, after resolving symbolic links | `LIBRARY is inside DEST` |

## Behaviour

### Reading the library

1. The database, with its write-ahead log and shared-memory index when there are any, is cloned into a temporary directory, so that the run reads one consistent snapshot while Photos goes on writing.
   Nothing in the library is ever changed.
2. The table that links albums to assets, and its two columns, are found by their name patterns, as their numbers change between versions of Photos.
   If there is no such table, the run fails, with the system's own message.
3. Assets in Recently Deleted are left out, and so are albums in Recently Deleted.

### Database

These are the tables and columns read from `database/Photos.sqlite`, a SQLite database whose layout Apple doesn't publish:

| Table | Column | Meaning |
| --- | --- | --- |
| `ZASSET` | `Z_PK` | The asset's key in other tables. |
| `ZASSET` | `ZUUID` | The asset's UUID. |
| `ZASSET` | `ZDIRECTORY`, `ZFILENAME` | Its file, at `originals/<ZDIRECTORY>/<ZFILENAME>` in the library. |
| `ZASSET` | `ZKINDSUBTYPE` | `2` for a Live Photo, whose video is in the same directory. |
| `ZASSET` | `ZTRASHEDSTATE` | `0`, or no value, unless the asset is in Recently Deleted. |
| `ZASSET` | `ZHIDDEN` | `1` for a hidden asset. |
| `ZADDITIONALASSETATTRIBUTES` | `ZASSET` | The `Z_PK` of the asset the row is about. |
| `ZADDITIONALASSETATTRIBUTES` | `ZTITLE`, `ZORIGINALFILENAME` | The asset's title and original file name. |
| `ZGENERICALBUM` | `Z_PK` | The album's key in other tables. |
| `ZGENERICALBUM` | `ZTITLE` | The album's title. |
| `ZGENERICALBUM` | `ZKIND` | `2` for an album the user made. |
| `ZGENERICALBUM` | `ZTRASHEDSTATE` | `0`, or no value, unless the album is in Recently Deleted. |

The table that links albums to assets has a name matching `Z_[0-9]*ASSETS`, and a column matching `Z_[0-9]*ALBUMS`, where `*` is any text.
That column holds the album's `Z_PK`, and the table's column matching `Z_[0-9]*ASSETS` holds the asset's.

### Wanted files

Each asset gives one wanted file in each folder it belongs in:

| Folder | Assets |
| --- | --- |
| The album's title | Each asset in that album |
| `Hidden` | Each hidden asset |
| `No Album` | Each asset in no album and not hidden |

- An asset in several albums gives a file in each.
- Albums with the same title share a folder, and an album called `No Album` shares it with the assets in no album.
- The file is named after the asset's original file name, or its file name in the library when there is no original name.
- When the asset has a title in Photos, the title and a space go in front of the name: `Sunset IMG_0001.HEIC`.
  A title of only spaces and `.` is no title, and a name that already starts with the title and a space doesn't get it again.
- When another asset in the library has the same name, title included, ignoring case, the asset's UUID is added before the extension: `IMG_0001 8C1E….HEIC`.
  The names are compared as they are in the library, before they are made safe, ignoring the case of ASCII letters only.
  This keeps apart a copy made to edit a photo, or a photo from another camera, which would otherwise share a file.
- A Live Photo also gives its video, named after the photo, with any UUID, and its extension replaced by `.mov`.
- The extension is what follows the last `.` in the name, and a name with no `.` has none.
- Folder and file names are made safe:
  - `/` and `:` become `-`, and control characters become a space.
  - Runs of spaces become one, and spaces and `.` are trimmed from the start, and spaces from the end, so that no file is hidden.
  - A name that is left empty becomes `Untitled`.
  - Names are not cut.
- Each wanted file takes the size and modification time of its file under `originals` in the library.
- An asset whose file is not in the library, because the original is only in iCloud, is warned about on standard error as `<name> is not downloaded`, once for each folder it belongs in, and has no size or time.

### Existing files

- The existing files are the regular files in folders under `DEST`, at any depth.
- Files directly in `DEST` are never existing files, so they are never changed or deleted.
- Hidden files, and everything in hidden directories, are left out.

### Changes

Wanted and existing files are matched by key.

| Wanted | Existing | Change |
| --- | --- | --- |
| Yes | No | `+`: clone it. |
| Yes, with a size and time | Yes, with a different time or size | `+`: clone it. |
| Yes, with a size and time | Yes, with the same time and size | None. |
| Yes, not downloaded | Either | None, so an existing file is kept, even with `-d`. |
| No | Yes | `-`: delete it, with `-d` only. |

- A `+` change names the file as the library names it, and a `-` change as it is in `DEST`.

### Cloning

- Each `+` change is printed, and then, unless `-n` is given, its folder is made and the library file is cloned to it, keeping the file's permission bits and modification time.
- A clone shares storage with the library until either is changed, so it takes no extra space.
- An existing file is never replaced, because originals don't change.
  If the path is taken, by a file of another asset or an album with the same name ignoring case, `<path> already exists, so it isn't cloned, as more than one photo or album has that name` is printed on standard error, and the run goes on.

### Deleting

- The `-` changes are held back until every other stage has succeeded.
  Only then is each one printed, and unless `-n` is given, its file deleted.
- Folders that a delete leaves empty are kept.

## Output

- Standard output lists each change, one per line: `+` or `-`, a tab, and the path relative to `DEST`.
- All the `+` changes come before the `-` changes.
  Within each, they are in the order of their keys, compared byte by byte.
- A run that changes nothing prints nothing, so the tool suits a regular `launchd` job.
- A dry run prints exactly the lines a real run would.
- Warnings go to standard error, one per wanted file, and don't change the exit status.

## Exit status

- Zero when every stage succeeded.
- Non-zero when validation failed, the library could not be read, a clone failed for any reason other than a taken path, or a delete failed.
- When reading the library or a clone fails, the run stops before it deletes anything.

## Non-functional requirements

### Streaming

- The run is one pipeline, from the database to the clones, with no stage's output held in memory.
- Sorting holds its input, but can spill to temporary storage.
- `DEST` is listed in full before the first clone.

### Joining instead of lookups

- The database's files are joined with the library's files, and the wanted files with the existing files, by sorting both sides and merging them in one pass.
- No file is looked up one at a time.

### Incremental runs

- A file is taken to be unchanged when its modification time and size match, so a run with nothing new reads no file contents.
- Clones keep the library file's modification time, so an unchanged asset matches its clone on every run.

### Safety

- The library is only read, from a snapshot of its database.
- With `-d`, only files in folders under `DEST` that the library doesn't account for are deleted, including files added there by hand.
- Deletes happen only after every other stage succeeded, so a failure part way never looks like deleted photos.

### Portability

- Runs on macOS only, under `/bin/bash` 3.2, using only tools that ship with macOS.
- Needs Full Disk Access for the program that runs it, because the library is protected.

## Limitations

- `DEST` must be on the same APFS volume as the library, for the clones to share storage.
- Edited versions are left out; only originals are cloned.
- Originals that are only in iCloud are skipped, and their existing clones are kept.
- iCloud Shared Albums are left out.
- When photos in a folder have the same name, ignoring case, only one is cloned, and the others are warned about on every run.
  A file in `DEST` is never replaced, so if the photo whose file it is goes, the file stays, and has to be deleted by hand.
- Folders emptied by `-d` are left in place.
- File names that contain a tab or a newline in `DEST` are not supported.
