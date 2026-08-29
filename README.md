# Nerve

Input conduction for Roblox. A game declares its actions and contexts; Nerve mints them, binds
them, rebinds them, suppresses them and polls them. **It never learns what a press means.**

## The line

| Nerve | The game |
|---|---|
| the declaration shape, and per-class context minting | the action names and the class list |
| rebinding, planned from defaults | the default keys |
| class-level suppression | when to suppress |
| the polling seam, with edge accounting | what a press *does* |
| the `InputBinding:Fire` path, and styles | which styles exist |
| the instruments | — |

Most of its value is **Roblox knowledge**, not game knowledge, which is what makes it portable:

- `InputAction:Fire` is deprecated where `InputBinding:Fire` carries Simulation Access.
- Server-created contexts replicate, and can therefore be predicted.
- A fired action with **no binding** is unpredictable — measured ~10× less reactive than the stock
  controller.
- A rebind planned from *overrides* silently drops cleared actions; plan from **defaults**.
- Suppression is `context.Enabled` — and it is state the **authoritative** side must know, not a
  client-local property write.

## Built standalone

Written against its own harness and adopted second. Moving a game's code into a package
carries that game's assumptions with it, so nothing here was lifted from one.
