# contactdump Specification

This document specifies what `contactdump` does, and the qualities its design relies on.
It describes behaviour, not how any particular version is written.

## Purpose

`contactdump` keeps a folder of vCard (`.vcf`) files in step with Apple Contacts, one file for each contact.
Each run writes only what changed, and prints nothing when nothing did.

## Terms

- **Contact**: a card in Apple Contacts, for a person or a company.
- **Name**: the contact's name as Contacts gives it, which for a company card is the company.
- **vCard**: the contact's vCard text, as Contacts gives it.
- **Destination**: the directory the files go in, `DEST`.
- **Wanted file**: a file that should be in the destination, worked out from Contacts without writing anything.
- **Existing file**: a file in the destination, at any depth, whose name ends in `.vcf` or `.vcf.tmp`, and that isn't hidden or in a hidden directory.
- **Key**: a path with its ASCII letters in lower case, used to compare paths ignoring case, as APFS volumes usually do.

## Invocation

```text
contactdump [-h] [-n] [-d] DEST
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
contactdump version <version>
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

## Validation

Each failure prints a message to standard error and exits with a non-zero status, before anything is read or changed.

| Condition | Message |
| --- | --- |
| Unknown option, a missing or extra argument, or an empty `DEST` | the usage text |
| `DEST` is not a directory | `DEST is not a directory` |

## Behaviour

### Reading Contacts

- Contacts is read through its scripting interface, which launches it if it isn't running, and leaves it running.
- Each contact's id, name, modification date and vCard are fetched for every contact at once, rather than one contact at a time.
- If Contacts can't be read, `Contacts can't be read. If access was refused, allow it in System Settings > Privacy & Security > Automation` is printed on standard error, and the run fails.

### Wanted files

Each contact gives one wanted file, directly in `DEST`: `<name>.vcf`.

- Names are made safe:
  - `/` and `:` become `-`, and control characters become a space.
  - Runs of spaces become one, and spaces and `.` are trimmed from the start, and spaces from the end, so that no file is hidden.
  - A name is then cut to 50 characters, counted as Unicode code points, and spaces trimmed from its end again, so that even a name of four-byte characters stays under the 255-byte limit.
  - A name that is left empty becomes `Untitled`.
- Contacts with the same file name, ignoring case, would share a file.
  Only the first, in order of id, is written, so it is always the same one, and for each of the others, `<path> is written for only one contact, as more than one contact has that name` is printed on standard error.
- The wanted file's size is the size of the vCard in bytes.
- Its modification time is the contact's modification date.
  A contact with no modification date has the start of 1970, in UTC.

### Content

Each file holds the contact's vCard exactly as Contacts gives it, with nothing added or changed.

### Changes

Wanted and existing files are matched by key.

| Wanted | Existing | Change |
| --- | --- | --- |
| Yes | No | `+`: write it. |
| Yes | Yes, with a different time or size | `+`: write it. |
| Yes | Yes, with the same time and size | None. |
| No | Yes | `-`: delete it, with `-d` only. |

- A `+` change names the file as Contacts names it, and a `-` change as it is in `DEST`.
- A `.vcf` file in a folder under `DEST` is never wanted, so `-d` deletes it.
- A leftover `.vcf.tmp` file is never wanted, so `-d` deletes it.

### Writing

- Each `+` change is printed, and then, unless `-n` is given, its content is written to `<path>.tmp` in `DEST`, given the wanted modification time, and moved into place.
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
- Warnings go to standard error, one per item, on every run, and don't change the exit status.

## Exit status

- Zero when every stage succeeded.
- Non-zero when validation failed, Contacts could not be read, or a write or a delete failed.
- When reading Contacts or a write fails, the run stops before it deletes anything.

## Non-functional requirements

### Streaming

- The run is one pipeline, from Contacts to the writes.
  Contacts prints one JSON line per contact as it goes, and each stage reads its input a record at a time.
- Sorting holds its input, but can spill to temporary storage.
- `DEST` is listed in full before the first write.

### Joining instead of lookups

- The wanted files are joined with the existing files by sorting both on their keys and merging them in one pass.
- Contacts with the same name are found in the same sorted pass, by comparing each record's key with the one before.

### Incremental runs

- A file is taken to be unchanged when its modification time and size match, so a run with nothing new writes nothing.
- A file is written once per change, and moved into place by a rename on the same volume.

### Safety

- Contacts is only read.
- With `-d`, only `.vcf` and `.vcf.tmp` files are deleted, so other files in `DEST` are never touched.
- Deletes happen only after every other stage succeeded, so a failure part way never looks like deleted contacts.
- A run that reads no contacts at all, and fails nothing, deletes every `.vcf` file with `-d`.

### Portability

- Runs on macOS only, under `/bin/bash` 3.2, using only tools that ship with macOS.
- Needs permission to control Contacts, which macOS asks for on the first run.

## Limitations

- Of contacts with the same name, ignoring case, only one is written, and the others are warned about on every run.
- Groups are left out.
- Each vCard is written as Contacts gives it, so what it holds, such as the photo, is up to Contacts.
- File names that contain a tab or a newline in `DEST` are not supported.
