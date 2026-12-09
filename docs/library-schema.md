# Library schema and formats

Source of truth for the SQL text: `CatalogSchema.sql` in `Sources/KinlofolioCatalog/CatalogSchema.swift`.
Schema version: `1`. Format id: `kinlofolio-catalog-1`.

An Android client can open the same tables in its own SQLite and apply the same operation JSON. Do not depend on SQLite rowids across devices. Every entity id is a UUID string in lowercase.

## Files

```
<library-root>/<group-uuid>/catalog.sqlite
<library-root>/<group-uuid>/objects/original/<blob-uuid>
<library-root>/<group-uuid>/objects/thumbnail/<blob-uuid>
<library-root>/<group-uuid>/objects/screen/<blob-uuid>
```

One catalog file per group. Blob ids are random. The SHA-256 of an original is a hex string in `item.sha256` and is never used as the file name.

## Tables

`op_log` is append-only. `action_json` is one `LibraryOperation` object. Replaying that log rebuilds items, tags, albums, places, folders, membership and versions. It does not rebuild thumbnails, screen JPEGs, OCR text or difference hashes.

`item` is the materialized photo or document. `visible = 0` is a tombstone; restore writes the item alive again. `date_start` is inclusive and `date_end` is exclusive, in microseconds of a floating Gregorian wall clock. `search_body` is the token string described below. `created_wall` is the import time. `edited_wall` and `edited_logical` are the hybrid clock of the last metadata change (caption, tags, date, favourite, trash, restore). Saving a thumbnail does not move them. Sort `edited` uses that pair, newest first. Sort `added` uses `created_wall`. Sort `dateDescending` and `dateAscending` use `sort_key`, the midpoint of the effective date.

`item_fts` is FTS5 `unicode61` over `search_body`, which is already split on spaces. `item_date_rt` is an R-tree of Unix day numbers (`dmin` inclusive, `dmax` exclusive). Queries still apply the microsecond predicate; the R-tree only narrows candidates.

`membership` is the observed-remove set for `tags`, `albums` and `places`. A member is present while any `add_tag` row for that element has `removed = 0`.

`register_entry` stores every concurrent value of a field. The item row keeps the preferred value (highest clock stamp) for indexing. `hasConflict` is true when more than one entry remains.

People are tags with `kind = person`. Places are separate rows so they can carry optional latitude and longitude. There is no face table.

## Operation JSON

```json
{
  "schemaVersion": 1,
  "id": "uuid",
  "groupID": "uuid",
  "deviceID": "uuid",
  "deviceSeq": 1,
  "hlc": {"wallMicros": 0, "logical": 0, "deviceID": "uuid"},
  "entityType": "item",
  "entityID": "uuid",
  "action": {"type": "setField", "field": "caption", "value": {"type": "string", "string": "hello"}, "observed": [], "observedLiveness": []}
}
```

`action.type` is one of `createItem`, `setField`, `addToSet`, `removeFromSet`, `writeLiveness`, `createTag`, `createAlbum`, `createPlace`, `createFolder`, `setFolderParent`, `addFile`.

Field values use `"type": "string" | "bool" | "int" | "date" | "uuid" | "null"`.

A date value is:

```json
{"startMicros": 0, "endMicros": 86400000000, "precision": "day", "certainty": "exact", "origin": "user", "label": "summer 1985", "tzOffsetMinutes": 480}
```

`label` and `tzOffsetMinutes` are omitted when absent. `endMicros` is exclusive. The `edtf` string is derived, not required in JSON. The subset is documented in `EDTF.swift`: calendar dates, `197X` decades, `19XX` century blocks, seasons `21`–`24`, `~` approximate, `?` uncertain, and `start/end` intervals whose ends are inclusive at their precision.

Tag ids are UUID version 5 of `kinlofolio.tag/<kind>/<normalized>` in the group UUID namespace. Normalization is NFC-free folding plus the search tokenizer: case, width and diacritics folded, CJK scalars separated by spaces. `家庭` and a second device typing `家庭` converge. `Family` and `family` converge. A person tag does not converge with a topic tag of the same letters.

## Search tokens

1. Decompose, drop combining marks, fold fullwidth ASCII, lowercase.
2. Each Han, Hiragana, Katakana or Hangul scalar is its own token.
3. Other letters and digits form words.
4. The index body is those tokens joined by spaces.
5. A query of consecutive CJK tokens becomes an FTS phrase `"北 京"`. A Latin word of two or more characters becomes a prefix `family*`. Digits and the words and/or/not/near are exact.

Overlap for "photos from 1985" is `date_start < end AND date_end > start`. `within` means the item interval sits inside the query. `contains` means the item covers the query. `near` expands the query by seven days and then overlaps.

## Derivatives

See ADR 0002. `derivative` rows point at thumbnail and screen blobs for one `item_file`. Versions are an `item_file` DAG via `parent_ids`. More than one head is a visible version conflict.

## Retention

A tombstone hides the item. `TombstoneRetention.days` is 30. `purgeExpiredObjects` deletes original and derivative files after that delay and leaves the operation log and the row. It is not scheduled automatically.
