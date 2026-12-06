# Plan: photodump

`photodump` clones the original photos and videos in an Apple Photos library into a folder per album.

Read [appdump.md](appdump.md) first: it covers the interface, output, the `join` of the two streams, and the tests that all the tools share.

## Usage

```text
photodump version 1.0.0
Copyright (c) 2026 Paul Beard.
Website: paulbeard.name

photodump clones the original photos and videos in an Apple Photos library into a folder per album.

Usage: photodump [-h] [-n] [-d] [-L LIBRARY] DEST

Options:
 -h         show this help
 -n         dry run: print the changes without making them
 -d         delete files in DEST for photos that are no longer in the library
 -L LIBRARY Photos library (default: the system library)
 DEST       destination directory

Examples:
  Clone the system library into a folder, removing deleted photos
    photodump -d ~/Dumps/Photos

Limitations:
  DEST must be on the same APFS volume as LIBRARY
  edited versions are left out, only originals are cloned
  originals that are only in iCloud are skipped
  iCloud Shared Albums are left out
```

## How it works

Photos has no scripting interface that gives the paths of its files: its AppleScript `export` command copies, and can't clone.
So `photodump` reads the library's own database, `database/Photos.sqlite`, and clones the files it names with `cp -c -p`.
A clone takes no extra space, and is almost instant.
`photodump` assumes clonefile is supported, so `DEST` must be on the same APFS volume as the library.

### Finding the library

- With `-L`, use `LIBRARY`.
  Check that it is a directory containing `database/Photos.sqlite`, else `LIBRARY is not a Photos library` and exit 1.
- Without `-L`, use the system library.
  Read its path from Photos' preferences, and fall back to `~/Pictures/Photos Library.photoslibrary`.
  Implemented: the system library's path wasn't found in any preferences a script can read (the `com.apple.Photos` and `com.apple.photolibraryd` domains are inside their containers), so the default is `~/Pictures/Photos Library.photoslibrary`, and `-L` names any other.
- Refuse a `DEST` inside `LIBRARY`, and a `LIBRARY` inside `DEST`.

### Reading the database

- Clone `Photos.sqlite`, and its `-wal` and `-shm` files if present, into the temporary directory, and query the copy with `sqlite3 -readonly`.
  This sees a consistent snapshot even while Photos is open and writing, and never locks or changes the real database.
- The database is Core Data's, and undocumented:
  - The album-to-asset join table's name changes between macOS versions (`Z_30ASSETS`, `Z_33ASSETS`).
    Find it from `sqlite_master` and `pragma_table_info`: the `Z_<n>ASSETS` table with a `Z_<n>ALBUMS` column.
  - The tables and columns used are assumed to be there: if one is missing, `sqlite3` fails, and `set -e` stops the run before it changes `DEST`.
- Implementation step: confirm each table and column below against a macOS 27 library before writing the queries.

Tables used:

| Table | Columns | Use |
| --- | --- | --- |
| `ZASSET` | `Z_PK`, `ZUUID`, `ZDIRECTORY`, `ZFILENAME`, `ZKIND`, `ZKINDSUBTYPE`, `ZTRASHEDSTATE`, `ZHIDDEN` | Each photo or video, and where its original is |
| `ZADDITIONALASSETATTRIBUTES` | `ZASSET`, `ZORIGINALFILENAME` | The file name it was imported with |
| `ZGENERICALBUM` | `Z_PK`, `ZTITLE`, `ZKIND`, `ZTRASHEDSTATE` | Albums the user made (`ZKIND` 2) |
| `Z_<n>ASSETS` | `Z_<n>ALBUMS`, `Z_<m>ASSETS` | Which assets are in which albums |

- One query joins the tables, and prints one tab-separated record per asset in each of its albums, as it goes:

```text
ALBUM  NAME  DIRECTORY  FILENAME  UUID  KINDSUBTYPE
```

  The query leaves out trashed assets and albums, picks the albums the user made, adds hidden assets to "Hidden", and gives "No Album" to an asset in none of them.
  It gives the parts of each file's path, but doesn't build the path: paths are built in the shell.
  Nothing is held in memory but the row being printed, so a library of any size streams.
- The query only turns tabs and line breaks into spaces, as they would split the records.
  The rest of the shared cleaning rules need regular expressions, which SQLite doesn't have, so an `awk` stage cleans `ALBUM` and `NAME` a line at a time.

### Which files

For each asset that isn't in the trash, including hidden ones, only the originals:

| Kind | Source | Destination name |
| --- | --- | --- |
| Photo or video | `originals/<ZDIRECTORY>/<ZFILENAME>` | `<name>.<ext>` |
| Live Photo video | `originals/<ZDIRECTORY>/<UUID>_3.mov` | `<name>.mov` |

- Edited versions are left out.
  An edited photo is cloned as it was before it was edited.
- Videos are cloned as well as photos: they are in the same albums, and leaving them out would surprise.

### File names

- Each file keeps its original name, `ZORIGINALFILENAME` (`IMG_1234.HEIC`), cleaned by the shared rules (`/` and `:` become `-`, and so on), but not cut short.
  If an asset has no original name, its `ZFILENAME` is used.
- A photo whose name another photo in the library shares, ignoring case, has its `ZUUID` added to its name: `IMG_1234 1A2B3C4D-5E6F-4A7B-8C9D-0E1F2A3B4C5D.HEIC`.
  Every photo with that name gets it, as the database doesn't say which is the original.
  The query finds them with a window function, `count(*) OVER (PARTITION BY lower(name))`, over the assets that aren't in the trash, before they are joined to their albums.
  This is for copies: duplicating a photo in Photos to edit the copy makes a second asset with the same original name, and an original the same size and age, so without the id the two would share one file, and the copy would never be cloned.
  It also tells apart photos from two cameras that both named a photo `IMG_0001.HEIC`.
  A photo is renamed when another with its name is added, or when the last other one is deleted; with `-d`, the old name is deleted.
- A Live Photo's video takes the photo's name with `.mov`: `IMG_1234.mov` beside `IMG_1234.HEIC`, so the pair stay together.
- Apart from that, names aren't changed to avoid clashes.
  Names that differ, but are the same once cleaned, or once a Live Photo's video is named, can still clash: if two photos would have the same file in a folder, ignoring case, because APFS volumes usually ignore case, the one whose path sorts first keeps it, and `cp -n` refuses the others, which get a warning on stderr, on every run: `cats/IMG_1234.mov already exists, so it isn't cloned, as more than one photo or album has that name`.
  This happens, for example, when a Live Photo's `IMG_1234.mov` and a separate video `IMG_1234.MOV` are in the same album.
  Each wanted and existing record starts with a key, its path with ASCII letters in lower case (`awk`'s `tolower`, in the C locale), so that the join with `DEST` compares paths ignoring case.
  macOS `join` has no option to ignore case, so the key does it.
  The `-` changes name the file as it is in `DEST`, and the `+` changes as Photos names it.
- One photo in two albums that share a folder, such as "Cats" and "cats", is wanted twice at one file.
  It is cloned once, and the second is refused with the same warning, on the first run only, as after that both match the clone.
  These albums shouldn't exist, so the warning is enough, and nothing removes the second record.

### Folders

```text
DEST/
    Italy 2026/
        IMG_1234 1A2B3C4D-5E6F-4A7B-8C9D-0E1F2A3B4C5D.HEIC
        IMG_1240.HEIC
        IMG_1240.mov
    Hidden/
        IMG_1250.HEIC
    No Album/
        Screenshot 2026-12-05 at 09.15.00.png
```

- Each album is a folder directly in `DEST`, whatever folder holds the album in Photos.
  Folders in Photos aren't kept, so the paths stay short, and don't change when an album is moved between folders.
  Album names are cleaned by the shared rules, and albums with the same name share a folder.
  Two albums whose names differ only in case, such as "Cats" and "cats", share one folder on disk, as APFS volumes usually ignore case.
  Only albums the user made (`ZKIND` 2) count: not smart albums, Memories, People, the built-in media type albums, the Hidden album, or iCloud Shared Albums.
- `No Album/` holds every asset that isn't in any of those albums.
  An album called "No Album" shares the folder with them.
  The query gives only each file's album name, or "No Album"; the shell joins it to the file name to make the path.
- Hidden photos are treated as being in an album called "Hidden", as well as in the albums they belong to (`ZHIDDEN` 1).
  So a hidden photo in no other album is in `Hidden/`, not `No Album/`.
  An album the user called "Hidden" shares the folder with them.
- An asset in three albums is cloned three times, which takes no extra space.

## Finding the changes

`photodump` joins two streams, as the shared plan describes.

### The wanted stream, from the library

1. The query prints each asset in each of its albums, and `awk` cleans the names.
   A `while read` loop builds `SRC  ALBUM  NAME` for the original, and for a Live Photo's video, and `sort` sorts them on `SRC`, the same way as the library's files.
2. `find` lists the files under the library's `originals`, with `stat -f '%N\t%z\t%m'`, as `SRC  SIZE  MTIME`, sorted on `SRC`.
   One `find` is far faster than a `stat` per wanted file, and a missing file simply has no record.
3. `join -a 1 -e -` on `SRC` gives each wanted file its size and modification time.
   An original that isn't on the Mac, because the library uses "Optimise Mac Storage", gets `-` for both, and a warning on stderr (`IMG_1234.HEIC is not downloaded`).
4. A `while read` loop joins the album and file name into `PATH`, reorders the fields to `PATH  SIZE  MTIME  SRC`, and the stream is sorted on `PATH`.

### The existing stream, from `DEST`

`find` lists the files in `DEST`'s folders, skipping hidden ones, with `stat -f`, as `PATH  SIZE  MTIME`, sorted on `PATH`.
Files directly in `DEST` aren't listed, because a photo is always in a folder, so they are never deleted.

### Comparing

- The two streams are joined on `PATH`, and each record turned into a change, as the shared plan describes.
- A file is unchanged only when its size and its modification time both match the library's file.
  `cp -p` keeps the modification time, and originals don't change, so each is cloned once.
- A file that is already in `DEST` is never replaced, even when it differs: `cp -n` refuses, and the tool warns.
  So if the photo whose file it is goes, and another photo with the same name, ignoring case, is left, the old file stays, and has to be deleted by hand.
- An asset whose original isn't downloaded keeps its existing clones in `DEST`, even with `-d`.

## Applying the changes

- `+`: create the album's folder, from its own column, with `mkdir -p`, then `cp -c -p -n` the source into place.
  If `cp` fails and the file exists, it is another photo's, so the tool warns and goes on; any other failure fails the run.
  There's no temporary file and `mv`: a clone is made in one step, so it is never left half written.
- `-` (with `-d`): delete the file. Folders that are left empty, such as a deleted album's, are kept.
  This removes photos deleted from the library, and photos removed from an album.
- Any file in a folder in `DEST` that the library doesn't account for is deleted with `-d`, including files added by hand; the README says so.
- As in the shared plan, deletes happen only once every stage has succeeded, so a failed query deletes nothing; a library with no photos at all deletes every clone with `-d`.

## Limitations

These are the lines of the help's `Limitations:`, with more detail for the README:

- `DEST` must be on the same APFS volume as `LIBRARY`.
- Edited versions are left out; only originals are cloned.
- Originals that are only in iCloud, because the library uses "Optimise Mac Storage", are skipped.
- iCloud Shared Albums are left out.
- When photos in a folder have the same name, ignoring case, only one is cloned, with a warning.

Also, for the README only:

- Photos in the Shared Library are included, as they are in the library.
- Keywords, captions, faces and locations aren't exported: they stay in the files' own metadata where the camera wrote them, and in Photos.
- RAW+JPEG pairs: only the original that Photos lists in `ZFILENAME` is cloned.
  Implementation step: check where the second file of a pair is recorded, and clone both if it's simple.
- The database layout is private to Apple, and may change in a macOS update; a missing table or column makes `sqlite3` fail, which stops the run rather than making a wrong copy.

## Tests

Following the shared plan, against a fixture library built by `test`:

- An album in a folder, which is cloned directly in `DEST`, an album called "No Album", one album at the top level, two albums whose names differ only in case, an asset in two albums, and an asset in none.
- A Live Photo, an edited photo (cloned as the original only), a video, a trashed photo, a hidden photo in an album (also in `Hidden/`), a hidden photo in none (only in `Hidden/`), and an asset whose original is missing.
- A Live Photo `IMG_0002.HEIC` and a video `IMG_0002.MOV` in the same album: only the Live Photo's `IMG_0002.mov` is cloned, and the video is warned about on every run.
- A photo in two albums whose names differ only in case: it is cloned once, with a warning on the first run.
- An edited copy of a photo, in the same album, and another photo with the same name in a different case: each is cloned with its id in its name.
- An asset with no original name.
- Deleting the video: the Live Photo's video is left as it is, and no longer warned about.
- A `-L` that isn't a library; a `DEST` inside the library.
- An asset removed from an album: kept without `-d`, deleted with it, and still in its other album.
