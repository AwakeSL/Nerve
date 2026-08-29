# Nerve — specification

Input conduction. A game declares contexts, actions, bindings and **styles**; Nerve mints them,
routes them, buffers them, and answers *what did the player ask for*.

## What the engine already does, and what it does not

Roblox's Input Action System gives you `InputContext`, `InputAction` and `InputBinding`: hardware to
action, with priority and sinking. That half is solved and Nerve does not reimplement it.

What IAS has no notion of — and what every action game rebuilds badly:

| | |
|---|---|
| **buffering** | a press that arrives slightly too early is dropped, and the game feels unresponsive in exactly the moments that matter |
| **sequences** | one button that punches, then kicks on a re-press inside a window |
| **hold vs tap** | the same key meaning two things by how long it is held |
| **chords** | two actions together meaning a third |
| **styles** | the same action bound differently per device, switchable mid-session |

⚠⚠ **These are one mechanism, not five.** Every one of them is *an input waiting for a state that
will accept it*. Buffering waits for a gate to open; a sequence waits for its predecessor; a hold
waits for time; a chord waits for its partner. Building them separately is how they end up
disagreeing.

## Declaring

```lua
nerve:action("punch",  { kind = "button", buffer = 0.25 })
nerve:action("kick",   { kind = "button", buffer = 0.25 })
nerve:action("sprint", { kind = "button", hold = 0.2 })
nerve:action("move",   { kind = "direction" })

nerve:style("desktop", { punch = "MouseButton1", sprint = "LeftShift" })
nerve:style("touch",   { punch = { touch = "PunchButton" } })

nerve:sequence("combo", { steps = { "punch", "kick" }, within = 0.5 })
```

⚠ A **style may change how you say a thing, never what you can say.** A style that names an action
no other style has is refused: it would make the game's vocabulary depend on the device.

## Buffering, and why it is a `take`

```lua
nerve:press("kick", now)          -- the player asks
...
if nerve:take("kick", now) then   -- the game's state machine asks back, later
    -- the press from 0.15s ago counts, because kick declared buffer = 0.25
end
```

⚠⚠ **`take` CONSUMES.** A buffered press must fire once, not every frame the gate is open, and
"peek then clear" is two calls a caller will eventually get wrong in one place.

⚠ **The timestamp is the PRESS, not the take.** A buffered input replayed at consume time is
attributed to the wrong moment, and on a predicted system the server then honours it at a different
instant than the client did — which is a desync with no error in it. `takeAt` returns the press
time for a caller that has to forward it.

## Coyote time is the same declaration

`buffer` is "the press arrived before the gate opened". A negative window is "the gate closed just
before the press" — coyote time. One field, one mechanism, both directions.

## Sequences

A sequence advances when its next step is pressed within `within` of the previous, and resets
otherwise. It emits the sequence's own name, so the game hears `combo` rather than reconstructing it
from two presses.

⚠ A sequence step that is not a declared action is refused, as is a `within` of zero — an instant
sequence is not a sequence.

## What it refuses at declare

| refused | because |
|---|---|
| a style naming an undeclared action | a device would change the vocabulary |
| an action with an unknown `kind` | the runtime could not route it |
| a sequence step that is not an action | it could never advance |
| `within` of zero or less | there would be no window to be inside |
| a negative `hold` | a hold that has already happened is a press |
| two sequences with the same first two steps | the second could never be reached |

## The engine adapter

`Mint` builds `InputContext` / `InputAction` / `InputBinding` from the declarations.

⚠ **`InputBinding:Fire`, never `InputAction:Fire`** — the latter is deprecated, and it is also the
one that does not carry Simulation Access, so a fired action with no binding is measurably ~10×
less reactive than the stock controller. That is not a style point: it is the difference between a
predicted input and one that waits a round trip.

⚠ **Suppression is `InputContext.Enabled`, and it is state the authoritative side must know.** A
purely client-local write moves the disagreement to the client/server boundary instead of removing
it. Nerve exposes suppression as a value; who owns it is the game's call.
