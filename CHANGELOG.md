### Guild Ledger: Forever — v1.7.6 (Upcoming)

- **Bug Fix — Officer Invite Ticket:** Made the `/ginvite` command box read-only so it can no longer be accidentally overwritten while moving, and prevented the popup from stealing WASD movement focus when it appears.
- **Bug Fix — Cross-Faction Alt Badges:** Fixed linked Horde/Alliance alts displaying as `[Unguilded Alt]` instead of their faction badge (`[Horde Alt]` / `[Alliance Alt]`) due to case-sensitive lookups, ruleset filtering, or missing synced alt metadata. Now also syncs faction/class/level metadata for external alts across the guild and detects faction via Battle.net.
