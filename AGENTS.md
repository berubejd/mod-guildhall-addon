# AGENTS.md

Working guide for AI coding assistants on **mod-guildhall-addon**. Humans: read
[README.md](README.md) first. [CLAUDE.md](CLAUDE.md) points here.

The behavior contract is [../mod-guildhall/docs/mod-guildhall-management-spec.md](../mod-guildhall/docs/mod-guildhall-management-spec.md)
(§4.3 addon console, §6 M-M4). Where this file and the spec disagree, **the spec wins**.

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

Install: copy the entire `GuildHall/` directory →
`World of Warcraft/Interface/AddOns/GuildHall/`. No patch/MPQ packaging.

---

## Protocol (v1)

| Direction | Message | Purpose |
|---|---|---|
| C→S | `hello:1` | Handshake on login |
| S→C | `hello-ok` / `hello-reject` | Capability |
| S→C | `open-console:{siteId}` | Butler opened console |
| C→S | `request-state:{siteId}` | Fetch full console state |
| S→C | `console-state:{name}~{cap}~{key\|label\|role\|group;…}` | Anchors/capacity (`group` may be empty) |
| C→S | `browse:{place\|swap}:{anchor}:{siteId}` | Category list for anchor |
| S→C | `nav-categories:{mode}~{anchor}~{label}~{bit:name;…}` | Categories |
| C→S | `browse-roles:{mode}:{anchor}:{cat}:{offset}:{siteId}[:groupFilter]` | Role page; `_` = ungrouped-only |
| S→C | `nav-role-groups:{mode}~{anchor}~{cat}~{GroupA;…}` | Group step when category has groups |
| S→C | `nav-roles:{mode}~{anchor}~{cat}~{offset}~{more}~{groupFilter}~{id\|name\|cost\|flag;…}` | Roles (`ok`/`broke`/`prereq`); filter echoed |
| C→S | `quote:{place\|swap}:{anchor}:{roleId}:{siteId}` | Confirm payload |
| C→S | `quote:remove:{anchor}:{siteId}` | Remove confirm payload |
| S→C | `quote:{mode}~{anchor}~{roleId}~{title}~{banner}~{lines}~{charge}~{can}` | Confirm UI (`banner`: `n`/`w`/`g`/`b`) |
| C→S | `place:{anchor}:{roleId}:{siteId}` | Place intent |
| C→S | `swap:{anchor}:{roleId}:{siteId}` | Swap intent |
| C→S | `remove:{anchor}:{siteId}` | Remove intent |
| S→C | `action-result:{ok\|error,…}` | Mutation result |
| S→C | `arrange-end` | Server ended arrange (timeout / last wisp / gossip exit) |
| S→C | `close-console` | Force-hide steward UI (e.g. property sold) |

Addon messages use prefix **`GHALL`**, sent WHISPER to self (server receives as
`LANG_ADDON` chat). Max ~255 bytes per message — role lists are paged by byte
budget (`ADDON_ROLE_PAGE_SIZE`). Large `console-state` chunking is still deferred.

---

## Visual target

**Hybrid WoW skin:** `UIPanelDialogTemplate` / dialog backdrops and Blizzard
fonts; layout follows [addon-console-mockup.html](../mod-guildhall/docs/addon-console-mockup.html)
(capacity strip, anchor rows, itemized confirm dialogs). Do not ship the mockup's
dark custom theme as the primary chrome. Nested group steps (M-M4) are additive.

---

## Milestones (addon-side)

| ID | Scope | Status |
|---|---|---|
| **M-M3a** | Scaffold, handshake, steward console frame | Done |
| **M-M3b** | Full console-state render + place/swap/remove confirms | Done |
| **M-M3c** | Arrange-mode / wisp parity + gossip fallback never dead | Done |
| **M-M4** | Dynamic optional `group` nesting (roles + anchors) | Done |

Server-side addon bridge lives in `mod-guildhall/src/GuildHouseAddonProtocol.cpp`.

### M-M4 (shipped)

- Optional authored `group` on **roles** and **anchors**; absence ⇒ flat list (dynamic).
- Trainer role groups: Class trainers / Profession trainers / Secondary skills.
- Anchor groups = site areas (Old Ironforge platforms); vendors stay flat until grouped in YAML.
- Entitlements stay on category bits; `group` is picker UX only.
- Same nesting in addon and gossip fallback (server owns both).
- Race safety: `nav-roles` echoes `groupFilter`; client drops superseded pages; quote abandons
  in-flight browse; `roleGroup` is set only when `ShowRoles` runs.

---

## Conventions

- No client-side price or capacity math — display server strings/numbers only.
- Keep Lua 5.1 / WoW 3.3.5 API compatibility (no `:` method sugar required).
- Version `GuildHall.PROTOCOL_VERSION` must match C++ `GuildHouseAddon::PROTOCOL_VERSION`.
- Keep the addon single-file (`GuildHall.lua`) unless the target client proves multi-file loads.
- Gossip dismiss from Lua must use `CloseGossip` / `HideUIPanel` — never raw
  `GossipFrame:Hide()` (breaks Escape → GameMenu).

---

## Git / commits — hard rule (non-negotiable)

**Agents must never run git write operations for the maintainer.** That includes, without
exception: `git add`, `git commit`, `git commit --amend`, `git push`, `git rebase`,
`git merge`, `git reset`, `git checkout`/`switch` that changes branches or discards work,
`git stash`, `git tag`, `gh pr create`, or any wrapper that creates/updates a commit or
remote ref.

- **Allowed:** read-only git inspection (`status`, `diff`, `log`, `show`) when needed to
  draft an accurate commit message.
- **Required instead:** after the work is ready, provide one or more ready-to-paste
  [Conventional Commit](https://www.conventionalcommits.org) messages (and which paths
  belong in each commit if split). Types: `feat|fix|docs|refactor|test|chore|build|ci`.
  Scope = milestone id (`M-M3a`–`M-M4`); imperative mood; no trailing period.
- **Do not** invent “the user asked to commit” from proximity (e.g. “close out the
  milestone”, “ready to ship”, “let’s commit”). Only the maintainer runs commits.
- If a user rule and this file ever conflict on git writes, **this file wins: do not commit.**

Keep protocol/version bumps in lockstep with the companion module when the wire changes;
docs-only commits may land in this repo alone.

---

## Current state (update as work lands)

- **v1.0.19** — M-M3a–c + M-M4 shipped and verified in-game.
- Handshake + steward console; place / swap / remove browse + in-frame confirms.
- Butler/wisp: addon path + gossip fallback when capable (stale-capability safe).
- Escape / gossip dismiss: `UISpecialFrames` + `CloseGossip`/`HideUIPanel` (v1.0.13+).
- Console hide / reopen clears confirm + browse nav; browse-roles uses byte-budget offsets.
- Arrange enter/exit toggles; badge flips on `action-result`; server `arrange-end` (v1.0.15–16).
- M-M4 grouping + race-safe role browse (v1.0.17–19).
