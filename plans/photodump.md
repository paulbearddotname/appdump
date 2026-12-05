# Plan: photodump

`photodump` clones the original photos and videos in an Apple Photos library into a folder per album.

Read [appdump.md](appdump.md) first: it covers the interface, output, the `join` of the two streams, and the tests that all four tools share.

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
    photodump -d ~/Photos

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
- The database is Core Data's, and undocumented, so the schema is checked before it is used:
  - The album-to-asset join table's name changes between macOS versions (`Z_30ASSETS`, `Z_33ASSETS`).
    Find it from `sqlite_master` and `pragma_table_info`: the `Z_<n>ASSETS` table with a `Z_<n>ALBUMS` column.
  - If an expected table or column is missing, stop with `LIBRARY has an unknown database layout`, rather than guess.
- Implementation step: confirm each table and column below against a macOS 27 library before writing the queries.

Tables used:

| Table | Columns | Use |
| --- | --- | --- |
| `ZASSET` | `Z_PK`, `ZUUID`, `ZDIRECTORY`, `ZFILENAME`, `ZKIND`, `ZKINDSUBTYPE`, `ZTRASHEDSTATE` | Each photo or video, and where its original is |
| `ZADDITIONALASSETATTRIBUTES` | `ZASSET`, `ZORIGINALFILENAME` | The file name it was imported with |
| `ZGENERICALBUM` | `Z_PK`, `ZTITLE`, `ZKIND`, `ZPARENTFOLDER`, `ZTRASHEDSTATE` | Albums (`ZKIND` 2) and folders (4000), and the root folder (3999) |
| `Z_<n>ASSETS` | `Z_<n>ALBUMS`, `Z_<m>ASSETS` | Which assets are in which albums |

- One query, using a recursive CTE to build each album's folder path, prints one tab-separated record per file wanted in `DEST`:

```text
SRC  PATH
```

  `SRC` is relative to `LIBRARY`, and `PATH` to `DEST`.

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
- A Live Photo's video takes the photo's name with `.mov`: `IMG_1234.mov` beside `IMG_1234.HEIC`, so the pair stay together.
- If two or more assets in the library would give the same file name, each of them gets a stable suffix: the first 8 characters of its UUID, before the extension.

  ```text
  IMG_1234 1A2B3C4D.HEIC
  IMG_1234 5E6F7A8B.HEIC
  ```

  - Clashes are found across the whole library, not just within one album, so a photo has the same name in every album it is in.
  - Names are compared without regard to case, because APFS volumes usually ignore case: `IMG_1234.MOV` and `img_1234.mov` clash.
  - All the names an asset gives are checked, so a Live Photo's `IMG_1234.mov` clashes with a separate video called `IMG_1234.MOV`.
    If any of an asset's names clash, all of its files get the suffix, so that a Live Photo's photo and video keep matching names.
  - The query finds clashes with a window function: `count(DISTINCT ZUUID) OVER (PARTITION BY lower(name))`.
  - The UUID never changes, so the suffix is stable.
    But a name gains a suffix when a second photo with that name is imported, and loses it when the other is deleted.
    The file is cloned again under its new name, and, with `-d`, the old name is deleted.

### Folders

```text
DEST/
    Albums/
        Holidays/
            Italy 2026/
                IMG_1234 1A2B3C4D.HEIC
                IMG_1240.HEIC
                IMG_1240.mov
    No Album/
        Screenshot 2026-12-05 at 09.15.00.png
```

- `Albums/` mirrors the albums and the folders that hold them.
  Album and folder names are cleaned by the shared rules.
  Only albums the user made (`ZKIND` 2) count: not smart albums, Memories, People, the built-in media type albums, the Hidden album, or iCloud Shared Albums.
- `No Album/` holds every asset that isn't in any of those albums.
  It's beside `Albums/` rather than inside it, so it can't clash with an album called "No Album".
- Hidden photos go in the albums they belong to, or in `No Album/`, like any other photo.
- An asset in three albums is cloned three times, which takes no extra space.

## Finding the changes

`photodump` joins two streams, as the shared plan describes.

### The wanted stream, from the library

1. The query prints `SRC  PATH` for each file wanted, sorted on `SRC`.
2. `find` lists the files under the library's `originals`, with `stat -f '%N\t%z\t%m'`, as `SRC  SIZE  MTIME`, sorted on `SRC`.
   One `find` is far faster than a `stat` per wanted file, and a missing file simply has no record.
3. `join -a 1 -e -` on `SRC` gives each wanted file its size and modification time.
   An original that isn't on the Mac, because the library uses "Optimise Mac Storage", gets `-` for both, and a warning on stderr (`IMG_1234.HEIC is not downloaded`).
4. `awk` reorders the fields to `PATH  SIZE  MTIME  SRC`, and the stream is sorted on `PATH`.

### The existing stream, from `DEST`

`find` lists the files under `DEST/Albums` and `DEST/No Album`, skipping hidden ones, with `stat -f`, as `PATH  SIZE  MTIME`, sorted on `PATH`.
Nothing outside those two folders is listed, so nothing outside them is ever deleted.

### Comparing

- The two streams are joined on `PATH`, and each record turned into a change, as the shared plan describes.
- A file is unchanged only when its size and its modification time both match the library's file.
  `cp -p` keeps the modification time, and originals don't change, so each is cloned once.
- An asset whose original isn't downloaded keeps its existing clones in `DEST`, even with `-d`.

## Applying the changes

- `+`: create the parent directory with `mkdir -p`, delete any existing file at `PATH`, because clonefile can't replace one, then `cp -c -p` the source into place.
  There's no temporary file and `mv`: a clone is made in one step, so it is never left half written.
- `-` (with `-d`): delete the file, then remove directories under `Albums/` and `No Album/` that the deletes left empty.
  This removes photos deleted from the library, and photos removed from an album.
- Anything inside `Albums/` and `No Album/` that the library doesn't account for is deleted with `-d`, including files added by hand; the README says so.
- The shared safety check applies: if the query returns no assets while `DEST` holds files, `-d` refuses.

## Limitations

These are the lines of the help's `Limitations:`, with more detail for the README:

- `DEST` must be on the same APFS volume as `LIBRARY`.
- Edited versions are left out; only originals are cloned.
- Originals that are only in iCloud, because the library uses "Optimise Mac Storage", are skipped.
- iCloud Shared Albums are left out.

Also, for the README only:

- Photos in the Shared Library are included, as they are in the library.
- Keywords, captions, faces and locations aren't exported: they stay in the files' own metadata where the camera wrote them, and in Photos.
- RAW+JPEG pairs: only the original that Photos lists in `ZFILENAME` is cloned.
  Implementation step: check where the second file of a pair is recorded, and clone both if it's simple.
- The database layout is private to Apple, and may change in a macOS update; the layout check makes that an error rather than a wrong copy.

## Tests

Following the shared plan, against a fixture library built by `test`:

- Two albums in a folder, one album at the top level, an asset in two albums, and an asset in none.
- A Live Photo, an edited photo (cloned as the original only), a video, a trashed photo, a hidden photo, and an asset whose original is missing.
- Two assets called `IMG_0001.HEIC`, and one called `img_0001.heic`: all three get suffixes.
- A Live Photo `IMG_0002.HEIC` and a video `IMG_0002.MOV`: both assets get suffixes, and the Live Photo's two files keep the same suffix.
- An asset with no original name.
- Deleting one of two clashing assets: the other's suffix goes, it is cloned under its plain name, and with `-d` the suffixed name is deleted.
- A `-L` that isn't a library; a `DEST` inside the library.
- An asset removed from an album: kept without `-d`, deleted with it, and still in its other album.
