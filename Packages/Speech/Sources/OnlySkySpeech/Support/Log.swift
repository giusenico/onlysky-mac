import os

/// Unified-log channel for the speech package. Transcripts and spoken text are never logged publicly:
/// anything that may contain them (including error descriptions) uses `privacy: .private`.
let speechLog = Logger(subsystem: "local.onlysky", category: "speech")
