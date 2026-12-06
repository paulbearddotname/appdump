# Plan: notedump

`notedump` writes an HTML file for each note in Apple Notes, in a folder per account and folder.

Read [appdump.md](appdump.md) first: it covers the interface, output, naming, the `join` of the two streams, and the tests that all the tools share.

## Usage

```text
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

## Why HTML as it is

Each file is exactly the HTML that Notes gives through scripting (`body`), with nothing added or changed, so nothing is lost in conversion, and no other tool is needed.
It keeps headings, bold and italic, lists, tables, links and images, opens in any browser, and Notes can import it.
The cost is that the markup is hard to read as text, and a note with photos makes a large file, because the images are inlined as base64.

- Notes' HTML is a fragment, not a full document: it has no `<!DOCTYPE>`, `<head>` or `<meta charset>`.
  Browsers show it correctly, but may guess the wrong character encoding for a note with non-ASCII text if it's opened from disk.
  Implementation step: check how Safari and Chrome open a fragment with non-ASCII text; if they get it wrong, list it as a limitation.
- The files are written as UTF-8.
- The HTML and CSS Style Guide doesn't apply, because `notedump` doesn't write any HTML of its own; it only copies Notes'.

## Layout

```text
DEST/
    iCloud/
        Recipes/
            Baking/
                2024-03-02 141502 Sourdough.html
        Notes/
            2026-12-05 090412 Shopping list.html
    On My Mac/
        Notes/
            2025-11-20 213000 Ideas.html
```

- One folder per account, then one per Notes folder, nested as in Notes.
  The account level is always there, so that the paths don't change when a second account is added.
- The Recently Deleted folder is left out.
- One file per note, named `<date> <title>.html`.
  - The date is the local date and time the note was created, `YYYY-mm-dd HHMMSS`.
    Not the modification date, so that editing a note doesn't rename its file.
  - The title is the note's name, which Notes takes from its first line.
    Changing the first line renames the file; with `-d`, the old name is deleted.
  - If two notes in a folder have the same creation time and name, ignoring case, each gets the hash of its `id` (`x-coredata://.../ICNote/p123`), as the shared plan describes.
- Folders, and accounts, with the same name, ignoring case, share a folder.
- The existing stream lists only `*.html` files, anywhere under `DEST`, so with `-d`, `notedump` deletes nothing else.

## Reading Notes

Fetching a note's `body` is the slow part, and bodies can be many megabytes, with inline images.
So `notedump` reads Notes twice: once for every note's details, without bodies, and once for the bodies of only the notes that changed.

1. The first JXA program walks each account, then each folder and its subfolders through `folders`, and finds each folder's parent with `container()`.
   It then prints one JSON line per note: the names of the folders from its account down to it, then the note's `id`, its hash, `name`, `creationDate`, `modificationDate`, and whether another note in its folder has the same creation time and name.
   It fetches each property for all the notes in a folder at once, and never fetches `body`.
2. `jq` cleans the names, one line at a time, and prints the note's fields, then its folder path: the folders' names from the account down, joined by `/`.
   This is the one path that `jq` builds, rather than the shell, as a note can be any number of folders deep, which a shell loop would have to split and walk.
   A shell loop reads the fields by name, and joins the folder path, the date and the title, adding the note's hash when its name is shared.
   That gives the wanted stream: path, `-` for the size, the modification date, and the note's `id`.
   The size isn't known without the body, so the modification date alone decides whether a note has changed, as the shared plan describes.
3. After the join, for each changed note, one at a time, the second JXA program gets the note's `id` and a target path, finds it with `notes.byId()`, and writes its `body` to the target as UTF-8, through `$.NSString.writeToFileAtomicallyEncodingError`.
   - The target is the temporary file `<final name>.tmp` in the note's directory in `DEST`, as the shared plan describes, which the shell then gives the note's modification time with `touch -d`, and moves into place with `mv -f`.
     So each changed note is written once, straight into `DEST`, and the body never passes through the shell.
   - The `id` and path are passed as arguments to `osascript -l JavaScript -e`, never spliced into the program text, and the path starts with `./`, so that a folder starting with `-` isn't taken as an option.
   - One `osascript` per note costs a fraction of a second each, so a first run over thousands of notes takes some minutes; later runs fetch only the notes that changed.
   - The program prints `ok`, or `locked` for a locked note, which the tool skips with a warning.
     If it fails, the tool warns that the note can't be read, and the run fails, so nothing is deleted.
4. Each `+` change is printed before its note is fetched, and with `-n`, nothing more is done, so the second program isn't run.

- Implementation step: check that a note's `modificationDate` changes with every edit to it, including to its attachments and checklists, because nothing else is compared.
- Implementation step: check on macOS 27 how `body` shows images (inline `data:` URIs or `<img>` with no source), checklists, tables and drawings, and record what it found in the README's Limitations.

## Locked notes

A locked note's body is encrypted with the note's password, so `notedump` can only export it when Notes has it unlocked.

- When the user unlocks locked notes in Notes, they stay unlocked until Notes locks them again: after some minutes without use, when the Mac sleeps, or when Notes quits.
  While they are unlocked, scripting should be able to read their `body`.
  So to include locked notes, unlock them in Notes, then run `notedump`.
- A locked note is in the wanted stream like any other, so its existing file in `DEST` is kept, even with `-d`.
  If it has changed but is still locked, the second program can't read its body: its `+` is still printed, as it is by a dry run, but it is skipped with a warning on stderr (`iCloud/Diary.html is locked`), and its old file is left as it is, to be brought up to date whenever `notedump` runs while it is unlocked.
- An exported locked note is plain HTML: the lock doesn't protect the copy in `DEST`.
  The README says so.
- Implementation steps:
  - Check that `body` of a locked note that is unlocked in Notes is readable through scripting on macOS 27, and what `body` gives for one that is locked (an error, an empty string, or a placeholder), so that the tool can tell the two apart.
  - Check whether a locked note's `name`, `creationDate` and `modificationDate` are readable while it is locked.
    If not, its file name can't be worked out, so it gets a wanted record with `-` for its time; with `-d`, nothing in that note's folder is deleted, and a warning says why.
- Rejected: decrypting locked notes from Notes' database with the password.
  It would mean asking for and handling the user's password, and depending on Notes' undocumented storage and encryption.

## Limitations

These expand on the help's `Limitations:`, for the README:

- Locked notes are skipped unless they are unlocked in Notes when `notedump` runs.
- Attachments other than images (PDFs, audio, scanned documents, maps, links shown as cards) aren't exported, because scripting can't save them.
- Checklist items lose their ticks.
- Tags show as plain `#words` in the text; smart folders aren't exported.
- Notes shared with you are exported like your own; who they are shared with isn't.

## Tests

Following the shared plan, with a stub `osascript` that, like the real one, prints fixture notes when given no arguments, and writes fixture bodies to the paths it is given:

- Nested folders, two accounts, an empty folder, and the Recently Deleted folder.
- A body is written byte for byte as the stub gave it.
- A locked note that is unlocked, which is written; and one that is locked, whose existing file survives `-d`.
- A note whose first line changes: the file is renamed, and the old one deleted with `-d`.
- An unchanged note: its body is never fetched (the stub records which ids it was asked for).
- A note whose modification date changes: only its body is fetched, and its file rewritten.
