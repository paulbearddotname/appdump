# Plan: contactdump

`contactdump` writes a vCard (`.vcf`) file for each contact in Apple Contacts.

Read [appdump.md](appdump.md) first: it covers the interface, output, naming, the `join` of the two streams, and the tests that all the tools share.
`contactdump` is built the same way as [eventdump](eventdump.md), but Contacts gives each contact's vCard text itself, so there is nothing to build.

## Usage

```text
contactdump version 1.0.0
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

## Layout

```text
DEST/
    Ann Smith.vcf
    Acme Ltd.vcf
```

- One file per contact, named `<name>.vcf`, directly in `DEST`.
  - The name is the contact's `name`, which Contacts gives as the company for a company card, cleaned and cut like a title.
    A contact with no name is `Untitled`.
- Contacts with the same name, ignoring case, would share a file.
  They are edge cases, so the wanted stream is sorted on the key, then the contact's id, and only the first record with each key is kept; the others are warned about, on every run: `Ann Smith.vcf is written for only one contact, as more than one contact has that name`.
  So the contact written is always the one with the lowest id, however the contacts are edited.
  The id is an extra last field of the wanted record, after the content, which `join` leaves out.
- There are no folders.
  Contacts' scripting interface doesn't give a contact's account, and a contact can be in any number of groups, so neither makes a folder.
- The existing stream lists only `*.vcf` files, anywhere under `DEST`, so with `-d`, `contactdump` deletes nothing else.

## Reading Contacts

The JXA program, run with `osascript -l JavaScript -`, fetches each property for every contact at once (`people.id()`, `people.name()`, `people.modificationDate()`, `people.vcard()`), then prints one JSON line per contact: its id, its name, its modification time, and its vCard.

- That is four Apple Events, however many contacts there are.
- The file's modification time is the contact's `modificationDate`, or 0 if it has none.

## Building the file

The vCard is written as Contacts gives it.
`jq` gives its size, and carries it as a JSON string through the join, as `eventdump` does; only the contacts that changed are written.

## Limitations

These expand on the help's `Limitations:`, for the README:

- Of contacts with the same name, only one is written (see Layout).
- Groups are left out, as a contact's vCard doesn't say which groups it is in.
- Each vCard is written as Contacts gives it, so what it holds, such as the photo, is up to Contacts.

## Tests

Following the shared plan, with a stub `osascript` printing fixture contacts:

- A person, a company, and a contact with no name.
- Two contacts with the same name, and two whose names differ only in case: the one with the lowest id is written, even when another sorts first by size, and the others are warned about on every run, until they go.
- A name with characters that aren't safe in a file name, and one longer than 50 characters.
- A contact whose vCard changes, and one whose name changes: the old file is deleted with `-d`.
- Contacts failing part way through, which deletes nothing.
