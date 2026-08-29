--!strict
-- THE ACCEPTANCE CASE: one button that punches, kicks on a re-press buffered during recovery, and
-- works the same driven by a key or by touch.

local Nerve = require("../src")

return function(t: any)
	local n = Nerve.new()
	n:action("strike", { kind = "button", buffer = 0.25 })
	n:action("kick", { kind = "button", buffer = 0.25 })
	n:style("desktop", { strike = "MouseButton1", kick = "MouseButton1" })
	n:style("touch", { strike = { touch = "StrikeButton" }, kick = { touch = "StrikeButton" } })
	n:sequence("combo", { steps = { "strike", "kick" }, within = 0.5 })

	-- ① THE BUFFER. The player presses kick at t=1.0, DURING the punch's recovery, when the game
	-- cannot accept it yet. Without a buffer the press is simply gone and the game feels
	-- unresponsive in exactly the moment that matters.
	n:press("kick", 1.0)
	-- The game is busy; it does not ask.
	t.ok(n:take("kick", 1.10) == true, "a press from 100ms ago is still takeable inside its buffer")

	-- ⚠ AND IT CONSUMED. A buffered press must fire once, not every frame the gate is open.
	t.ok(not n:take("kick", 1.11), "taking it again finds nothing -- take consumes")

	-- Past the window it is gone, and counted rather than silently dropped.
	n:press("kick", 2.0)
	t.ok(not n:take("kick", 2.30), "a press older than its buffer is not takeable")
	t.eq(n:stats().expired, 1, "and the expiry is counted")

	-- ② THE TIMESTAMP IS THE PRESS, NOT THE TAKE. A buffered input replayed at consume time is
	-- attributed to the wrong instant, and on a predicted system the server then honours it at a
	-- different moment than the client did -- a desync with no error in it.
	n:press("strike", 3.0)
	t.eq(n:takeAt("strike"), 3.0, "the press time is available before taking")
	t.ok(n:take("strike", 3.2), "and the take succeeds inside the window")

	-- ③ THE SEQUENCE. Strike then kick inside the window emits `combo`, so the game hears the
	-- combo rather than reconstructing it from two presses.
	local combo = Nerve.new()
	combo:action("strike", { buffer = 0.25 })
	combo:action("kick", { buffer = 0.25 })
	combo:sequence("combo", { steps = { "strike", "kick" }, within = 0.5 })

	combo:press("strike", 10.0)
	t.eq(#combo:drain(), 0, "one press is not yet a combo")
	combo:press("kick", 10.3)
	local fired = combo:drain()
	t.eq(#fired, 1, "the second press inside the window completes it")
	t.eq(fired[1].name, "combo", "and it is named")
	t.eq(fired[1].at, 10.3, "stamped at the press that completed it")
	t.eq(#combo:drain(), 0, "draining twice yields nothing -- it was taken")

	-- Too slow: the window passes, so the second press does not complete it.
	combo:press("strike", 20.0)
	combo:press("kick", 21.0)
	t.eq(#combo:drain(), 0, "a press outside the window does not complete the sequence")

	-- ⚠ A SLOW FIRST ATTEMPT MUST NOT EAT THE NEXT ONE'S FIRST PRESS. After the window lapses, a
	-- press of the first step restarts the sequence rather than being dropped.
	combo:press("strike", 30.0)
	combo:press("strike", 31.0) -- too late for the first, but this IS a fresh first step
	combo:press("kick", 31.2)
	local restarted = combo:drain()
	t.eq(#restarted, 1, "a lapsed sequence restarts on the next first-step press")
	t.eq(restarted[1].at, 31.2, "and completes from there")

	-- ④ THE SAME ACTIONS, DRIVEN BY TOUCH. A style changes HOW you say a thing, never what.
	t.eq(n:stats().style, "desktop", "the first style declared is the active one")
	t.eq(n:bindingFor("strike"), "MouseButton1", "and its binding is the desktop one")
	n:useStyle("touch")
	t.eq(n:stats().style, "touch", "the style switches")
	t.ok(type(n:bindingFor("strike")) == "table", "and the binding is now the touch one")

	-- ⚠ The RUNTIME is identical: the same press, buffer and take, on touch.
	n:press("kick", 40.0)
	t.ok(n:take("kick", 40.1), "buffering behaves identically under a touch style")

	t.err(function()
		local bad = Nerve.new()
		bad:action("jump")
		bad:style("gamepad", { jump = "ButtonA", crouch = "ButtonB" })
	end, "binds undeclared actions", "a style naming an action no other style has is refused")

	-- ⑤ COYOTE TIME IS THE SAME DECLARATION WITH A NEGATIVE WINDOW: the press arrives just AFTER
	-- the moment it applies to, rather than just before.
	local coyote = Nerve.new()
	coyote:action("jump", { buffer = -0.15 })
	coyote:press("jump", 50.0)
	-- The gate was open at 49.9 -- 100ms BEFORE the press. Still valid.
	t.ok(coyote:take("jump", 49.9), "a press 100ms after the gate closed is still taken")
	coyote:press("jump", 60.0)
	t.ok(not coyote:take("jump", 59.7), "but 300ms after it is not")

	-- ⑥ HOLD VERSUS TAP on one key.
	local hold = Nerve.new()
	hold:action("sprint", { hold = 0.2 })
	hold:press("sprint", 70.0)
	t.ok(not hold:isHold("sprint", 70.1), "not yet a hold at 100ms")
	t.ok(hold:isHold("sprint", 70.25), "a hold at 250ms")
	hold:release("sprint", 70.3)
	t.ok(not hold:isHold("sprint", 70.4), "and no longer held once released")
	t.ok(not hold:wasTap("sprint"), "a 300ms press was not a tap")

	hold:press("sprint", 80.0)
	hold:release("sprint", 80.05)
	t.ok(hold:wasTap("sprint"), "a 50ms press was a tap")

	-- ⚠ A tap is only answerable AFTER the release. Reporting one while the key is still down is
	-- how a hold gets its first frames stolen.
	hold:press("sprint", 90.0)
	t.ok(not hold:wasTap("sprint"), "mid-press it is neither yet")

	-- ⑦ CHORDS: two held at once meaning a third.
	local chord = Nerve.new()
	chord:action("left")
	chord:action("right")
	chord:press("left", 100)
	t.ok(not chord:chord({ "left", "right" }), "one of two is not a chord")
	chord:press("right", 100.05)
	t.ok(chord:chord({ "left", "right" }), "both held is")
	chord:release("left", 100.2)
	t.ok(not chord:chord({ "left", "right" }), "and releasing one ends it")
	t.ok(not chord:chord({}), "an empty chord is not held")
end
