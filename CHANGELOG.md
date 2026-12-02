### Guild Ledger: Forever — v1.7.5

- **Reworked Settings Menu:** Completely overhauled 5-tab Settings menu for a cleaner user experience and much deeper customization (including separate toggles for Known vs. Undiscovered Flight Masters on the World Map).
- **Audio & Achievement Polish:** Expanded alert sound options to 20 verified WoW sound presets, added an Achievement Banner toggle, and introduced a Blizzard-style golden shine sweep animation on Achievement popups.
- **Guild-Only Chat Badges:** Rank crest badges are now strictly scoped to Guild and Officer chat channels for cleaner public/party chat.
- **Preparation\* — Protocol 2 Network (Dual-Stack):** Added Dual-Stack networking with built-in compression to maintain compatibility with older versions until v2.0.0 (Sunset update), ultimately reducing network traffic by ~70–80%. Also includes enhanced packet & buffer security hardening.
- **Preparation\* — GM/Officer Permission Manager:** Added the underlying RBAC permission & policy sync engine ahead of v2.0.0 (Sunset update), where Guild Masters and Officers will be able to manage per-rank and per-member addon permissions.
- **Preparation\* — Upcoming Raid Features:** Laying the groundwork for planned Raid Management tools.
- **Bug Fixes:**
  - Fixed an issue where using Hearthstone as the first step of a planned route drew an extra straight line toward the travel pin on the World Map.
  - Made the `/ginvite` command box on Officer Invite Tickets read-only and prevented it from stealing movement focus on popup open.

*\*Preparation means these features are not yet visible in the UI, as their underlying architecture is being deployed in advance. They will become fully functional in upcoming updates.*
