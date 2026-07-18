# mod-guildhall-addon

WoW 3.3.5 client addon — guild hall **steward console** for [mod-guildhall](../mod-guildhall).

## Install (dev)

Copy the `GuildHall/` folder into your client's add-ons directory:

```
Interface/AddOns/GuildHall/
```

Log in on a character with the addon enabled. On login it sends a protocol
handshake to the server (`GHALL` prefix). Officers who interact with the hall
butler get the console when the server recognizes the addon; otherwise the
gossip fallback in the module applies.

## Docs

- Design: [mod-guildhall-management-spec.md](../mod-guildhall/docs/mod-guildhall-management-spec.md)
- UI mockup (IA): [addon-console-mockup.html](../mod-guildhall/docs/addon-console-mockup.html)
- Agents: [AGENTS.md](AGENTS.md)

## Status

**M-M3a–c + M-M4 done** (v1.0.19). Single-file addon — **`GuildHall/GuildHall.lua`** only
(listed alone in `GuildHall.toc`). Some clients ignore subfolder paths in the `.toc`.

On login you should see **"Guild Hall v1.0.19 loaded."** Use `/ghdebug` (reports
`ready=true` when the frame was built). Place / swap / remove confirms are in-frame;
optional `group` nesting matches the server gossip fallback (flat sites unchanged).
