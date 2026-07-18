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
| C→S | `place:{anchor}:{roleId}` | Intent |
| C→S | `swap:{anchor}:{roleId}` | Intent |
| C→S | `remove:{anchor}` | Intent |
| S→C | `action-result:{ok\|error,...}` | Mutation result |

Addon messages use prefix **`GHALL`**, sent WHISPER to self (server receives as
`LANG_ADDON` chat). Max ~255 bytes per message — large state uses
request/response + chunking (see spec §7.2.5).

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
| **M-M3b** | Full console-state render + place/swap/remove confirms | Pending |
| **M-M3c** | Arrange mode row + parity with gossip flows | Pending |

Server-side addon bridge lives in `mod-guildhall/src/GuildHouseAddonProtocol.cpp`.

---

## Conventions

- No client-side price or capacity math — display server strings/numbers only.
- Keep Lua 5.1 / WoW 3.3.5 API compatibility (no `:` method sugar required).
- Version `GuildHall.PROTOCOL_VERSION` must match C++ `GuildHouse::ADDON_PROTOCOL_VERSION`.
- Keep the addon single-file (`GuildHall.lua`) unless the target client proves multi-file loads.

---

## Current state (update as work lands)

- Handshake + steward console frame wired (M-M3a).
- Server sends gossip fallback when addon not capable.
- Confirm dialogs and full intent round-trip: **not yet complete** (M-M3b).
