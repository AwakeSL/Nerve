# nerve

**Input buffering, sequences, holds and chords — the half the Input Action System has no notion of.**

Roblox's Input Action System already turns hardware into actions with priority and sinking. Nerve
sits on top and answers the question a game actually asks: *did the player ask for this, recently
enough to count?*

```lua
local Nerve = require(path.to.Nerve)
local Mint = require(path.to.Nerve.Mint)

local nerve = Nerve.new()

nerve:action("strike", { kind = "button", buffer = 0.25 })
nerve:action("kick",   { kind = "button", buffer = 0.25 })
nerve:action("sprint", { kind = "button", hold = 0.2 })
nerve:action("move",   { kind = "direction" })

nerve:style("desktop", { strike = "MouseButton1", sprint = "LeftShift" })
nerve:style("touch",   { strike = { touch = "StrikeButton" } })

nerve:sequence("combo", { steps = { "strike", "kick" }, within = 0.5 })

-- Build the engine's InputContext / InputAction / InputBinding from the declaration.
local context, actions = Mint.context(nerve, { parent = playerScripts, priority = 100 })

-- feed it
nerve:press("kick", os.clock())
nerve:release("kick", os.clock())

-- the game's state machine asks back, later
if nerve:take("kick", os.clock()) then      -- consumes; a press from 150ms ago still counts
    local when = nerve:takeAt("kick")       -- the PRESS time, for anything predicted
end

nerve:isHold("sprint", now)                 -- held past its threshold
nerve:wasTap("sprint")                      -- pressed and released under it
nerve:chord({ "left", "right" })            -- both down at once

for _, done in nerve:drain() do
    print(done.name)                        --> "combo"
end
```

- **Buffering, sequences, holds and chords are one mechanism** — each is an input waiting for a state
  that will accept it. Built separately they end up disagreeing about the same press.
- **`take` consumes** — a buffered press fires once, not every frame the gate is open.
- **`takeAt` gives the press time, not the take time** — a buffered input attributed to when it was
  consumed is honoured by a server at a different instant than the client predicted, which is a
  desync with no error in it.
- **Coyote time is the same field with a negative window** — the press arriving just after the moment
  it applies to, rather than just before.
- **A lapsed sequence restarts on its own first step**, so a slow first attempt does not eat the
  opening of the next one.
- **A style changes how you say a thing, never what you can say** — a style naming an action no other
  style has is refused, so a device cannot change the vocabulary.
- **`Mint` uses `InputBinding:Fire`**, never the deprecated `InputAction:Fire`, which is also the one
  that does not carry Simulation Access.

`docs/Spec.md` is the build spec the implementation is held to.

## Install

```toml
[dependencies]
Nerve = "awakesl/nerve@0.1.0"
```

## Development

```
lune run scripts/headless      # the suite
selene src test scripts        # lint
```
