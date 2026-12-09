# ADR 0001: Independent application with selective upstream reuse

Status: initial direction, December 7, 2026.

Kinlofolio is an independent application, not a full BitChat app fork.
Evaluate selected BitChat crypto and nearby transport components behind Kinlofolio interfaces.
Preserve upstream copyright and license notices, record exact revisions and modifications,
and maintain an update strategy. Credit alone is not sufficient license compliance.

The initial foundation contained no upstream code. A later isolated experiment reuses BitChat's
NoiseProtocol.swift and pinned vector fixtures under its Unlicense; see ThirdParty/README.md.
Production adoption still depends on security, lifecycle and interoperability review.
Tinode remains the first relay candidate; Matrix remains the comparison candidate.
The experiment does not demonstrate a complete encrypted messaging integration.

Local Memories and Documents are recorded separately in [ADR 0002](adr-0002-local-catalog.md). That decision does not choose a cipher or a relay.
