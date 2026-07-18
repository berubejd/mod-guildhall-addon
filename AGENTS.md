# AGENTS.md

Working guide for AI coding assistants on **mod-guildhall-addon**. Humans: read
[README.md](README.md) first. [CLAUDE.md](CLAUDE.md) points here.

The behavior contract is [../mod-guildhall/docs/mod-guildhall-management-spec.md](../mod-guildhall/docs/mod-guildhall-management-spec.md)
(§4.3 addon console). Where this file and the spec disagree, **the spec wins**.

---

## What this addon is

Client-side steward console for **mod-guildhall** (AzerothCore WotLK 3.3.5a).
Officers with the addon installed interact with the butler and receive a real
frame instead of the gossip fallback. The server is sole authority: the addon
sends **intents** only; all prices, capacity, and eligibility come from server
state messages.

**Companion module:** [../mod-guildhall](../mod-guildhall) — C++ module, SQL,
catalog. Protocol constants must stay in sync (`GHALL` prefix, protocol version).

---

## Layout

```
mod-guildhall-addon/
  GuildHall/
    GuildHall.toc              # lists GuildHall.lua ONLY
    GuildHall.lua              # entire addon (protocol, state, UI)
  README.md
  AGENTS.md
  CLAUDE.md
```

**Important (3.3.5):** Some clients do not load `.toc` entries under subfolders.
Keep the addon single-file until we have proof a multi-file layout works in the
target install path.

Install: copy `GuildHall/` → `World of Warcraft/Interface/AddOns/GuildHall/`

---

## Protocol (v1)

| Direction | Message | Purpose |
|---|---|---|
| C→S | `hello:1` | Handshake on login |
| S→C | `hello-ok` / `hello-reject` | Capability |
| S→C | `open-console:{siteId}` | Butler opened console |
| C→S | `request-state:{siteId}` | Fetch full console state |
| S→C | `console-state:{payload}` | Anchors/capacity (may chunk later) |
| C→S | `browse:{place\|swap}:{anchor}:{siteId}` | Category list for anchor |
| S→C | `nav-categories:{mode}~{anchor}~{label}~{bit:name;…}` | Categories |
| C→S | `browse-roles:{mode}:{anchor}:{cat}:{page}:{siteId}` | Role page |
| S→C | `nav-roles:{mode}~{anchor}~{cat}~{page}~{more}~{id\|name\|cost\|flag;…}` | Roles (`ok`/`broke`/`prereq`) |
| C→S | `quote:{place\|swap}:{anchor}:{roleId}:{siteId}` | Confirm payload |
| C→S | `quote:remove:{anchor}:{siteId}` | Remove confirm payload |
| S→C | `quote:{mode}~{anchor}~{roleId}~{title}~{banner}~{lines}~{charge}~{can}` | Confirm UI (`banner`: `n`/`w`/`g`/`b`) |
| C→S | `place:{anchor}:{roleId}:{siteId}` | Place intent |
| C→S | `swap:{anchor}:{roleId}:{siteId}` | Swap intent |
| C→S | `remove:{anchor}:{siteId}` | Remove intent |
| S→C | `action-result:{ok\|error,…}` | Mutation result |

Addon messages use prefix **`GHALL`**, sent WHISPER to self (server receives as
`LANG_ADDON` chat). Max ~255 bytes per message — role lists are paged
(`ADDON_ROLE_PAGE_SIZE = 8`). Large `console-state` chunking is still deferred.

---

## Visual target

**Hybrid WoW skin:** `UIPanelDialogTemplate` / dialog backdrops and Blizzard
fonts; layout follows [addon-console-mockup.html](../mod-guildhall/docs/addon-console-mockup.html)
(capacity strip, anchor rows, itemized confirm dialogs). Do not ship the mockup's
dark custom theme as the primary chrome.

---

## Milestones (addon-side)

| ID | Scope | Status |
|---|---|---|
| **M-M3a** | Scaffold, handshake, steward console frame | Done |
| **M-M3b** | Full console-state render + place/swap/remove confirms | Done |
| **M-M3c** | Arrange-mode / wisp parity + gossip fallback never dead | Done |
| **M-M4** | Dynamic optional `group` nesting (roles + anchors) | Done |

Server-side addon bridge lives in `mod-guildhall/src/GuildHouseAddonProtocol.cpp`.

### M-M4 notes (do not implement until after M-M3c)

Locked planning (see management spec §6 M-M4 / authoring spec §5.1):

- Optional authored `group` on **roles** and **anchors**; absence ⇒ flat list (dynamic).
- Trainer role groups use longer labels: Class trainers / Profession trainers / Secondary skills.
- Anchor groups = site areas for large halls; vendors stay flat until grouped in YAML.
- Entitlements stay on category bits; `group` is picker UX only.
- Same nesting in addon and gossip fallback.

---

## Conventions

- No client-side price or capacity math — display server strings/numbers only.
- Keep Lua 5.1 / WoW 3.3.5 API compatibility (no `:` method sugar required).
- Version `GuildHall.PROTOCOL_VERSION` must match C++ `GuildHouseAddon::PROTOCOL_VERSION`.
- Keep the addon single-file (`GuildHall.lua`) unless the target client proves multi-file loads.

---

## Current state (update as work lands)

- Handshake + steward console frame wired (M-M3a).
- Place / swap / remove browse + in-frame confirms wired (M-M3b).
- Butler/wisp: addon path + gossip fallback when capable (stale-capability safe).
- Escape closes console via `UISpecialFrames`; gossip dismiss must use `CloseGossip`/`HideUIPanel`
  (raw `GossipFrame:Hide()` breaks Escape → GameMenu) — v1.0.13+.
- Console hide / reopen clears confirm + browse nav (v1.0.14+); browse-roles uses byte-budget offsets.
- Arrange enter/exit toggles from the main row; badge flips on `action-result` (v1.0.15+).
- Server pushes `arrange-end` on timeout / last-wisp / gossip exit so the badge cannot stick (v1.0.16+).
- M-M4: optional authored `group` on roles/anchors; dynamic group step in console + gossip (v1.0.17+).
- nav-roles echoes groupFilter; client drops superseded in-flight pages (v1.0.18+).
- Clear roleGroup when returning to role-groups so confirm cancel cannot misroute (v1.0.19+).
- Quote abandons in-flight browse; roleGroup set only when ShowRoles runs.
