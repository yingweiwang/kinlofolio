# Product specification — draft 0

Accounts belong to independent one-person, two-person or multi-person groups.
Each device has its own verified identity. There is no global family administrator.
Each group owns conversations, albums and documents. Administrators manage membership;
members read shared group content. Smaller audiences use separate groups in version 1.

Navigation target: Home, Chats, Memories, Documents plus explicit group selection.
Every item displays its audience. A personal group is a full library across the owner's devices.

Album target: original-preserving import, thumbnails, captions, favorites, albums, offline download,
resumable transfer and export. Import never deletes the source. Live Photo handling remains undecided.
Document target: folders, tags, local title/type/date search, previews, scanning, immutable versions and export.
Concurrent changes must expose conflicts; deletion requires tombstones and a documented retention rule.

Transport settings: Automatic, Server only, Nearby only; independent nearby path switches.
Nearby only cannot use cloud discovery, media fetches or hidden relays.
Nearby version 1 operates with previously enrolled devices and established groups.
Offline admission and membership changes wait for online completion.
Show queued, locally present, server available and synchronized states separately from backup protection.

Deferred: calls, public discovery, facial recognition, collaborative document editing.
