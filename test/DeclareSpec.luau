--!strict
local Nerve = require("../src")

return function(t: any)
	t.err(function()
		Nerve.new():action("")
	end, "needs a name", "an unnamed action is refused")

	t.err(function()
		local n = Nerve.new()
		n:action("a")
		n:action("a")
	end, "already declared", "a duplicate action is refused")

	t.err(function()
		Nerve.new():action("a", { kind = "telepathy" })
	end, "could not route", "an unknown action kind is refused")

	t.err(function()
		Nerve.new():action("a", { hold = -1 })
	end, "negative hold", "a negative hold is refused -- a hold that already happened is a press")

	t.err(function()
		Nerve.new():useStyle("ghost")
	end, "not declared", "switching to an undeclared style is refused")

	t.err(function()
		local n = Nerve.new()
		n:action("a")
		n:sequence("s", { steps = { "a" }, within = 1 })
	end, "at least two steps", "a one-step sequence is refused")

	t.err(function()
		local n = Nerve.new()
		n:action("a")
		n:sequence("s", { steps = { "a", "ghost" }, within = 1 })
	end, "not a declared action", "a sequence stepping through an undeclared action is refused")

	t.err(function()
		local n = Nerve.new()
		n:action("a")
		n:action("b")
		n:sequence("s", { steps = { "a", "b" }, within = 0 })
	end, "within of 0", "a zero window is refused -- there would be nothing to be inside")

	-- ⚠ Two sequences sharing their first two steps: the second could never be reached, because the
	-- first always claims the advance. Refused rather than silently shadowed.
	t.err(function()
		local n = Nerve.new()
		n:action("a")
		n:action("b")
		n:action("c")
		n:sequence("one", { steps = { "a", "b" }, within = 1 })
		n:sequence("two", { steps = { "a", "b", "c" }, within = 1 })
	end, "could never be reached", "a sequence shadowed by an earlier one is refused")

	-- Sharing only the FIRST step is fine: the second press still distinguishes them.
	local ok = Nerve.new()
	ok:action("a")
	ok:action("b")
	ok:action("c")
	ok:sequence("ab", { steps = { "a", "b" }, within = 1 })
	ok:sequence("ac", { steps = { "a", "c" }, within = 1 })
	ok:press("a", 0)
	ok:press("c", 0.2)
	local fired = ok:drain()
	t.eq(#fired, 1, "two sequences sharing a first step still resolve")
	t.eq(fired[1].name, "ac", "and the second press picks the right one")

	-- Unknown actions are ignored rather than fatal: input arrives from a device and a stray name
	-- must not take the frame down.
	local quiet = Nerve.new()
	quiet:action("a")
	quiet:press("ghost", 0)
	quiet:release("ghost", 1)
	t.ok(not quiet:take("ghost", 0), "an undeclared action takes nothing")
	t.eq(quiet:stats().presses, 0, "and is not counted as a press")

	-- An action with no buffer is takeable only at the instant of the press.
	local instant = Nerve.new()
	instant:action("now")
	instant:press("now", 5)
	t.ok(instant:take("now", 5), "a zero buffer is takeable at the press instant")
	instant:press("now", 6)
	t.ok(not instant:take("now", 6.01), "and not a moment later")

	-- sweep clears what take would have expired lazily, so counters reflect reality without
	-- anything asking.
	local swept = Nerve.new()
	swept:action("a", { buffer = 0.1 })
	swept:press("a", 0)
	swept:sweep(1.0)
	t.eq(swept:stats().expired, 1, "sweep expires a stale press")
	t.ok(not swept:take("a", 1.0), "which is then not takeable")

	-- sweep also resets a stalled sequence.
	local stalled = Nerve.new()
	stalled:action("a")
	stalled:action("b")
	stalled:sequence("s", { steps = { "a", "b" }, within = 0.2 })
	stalled:press("a", 0)
	stalled:sweep(5)
	t.eq(stalled:stats().sequenceResets, 1, "sweep resets a stalled sequence")
	stalled:press("b", 5.05)
	t.eq(#stalled:drain(), 0, "so a late second step does not complete it")

	-- isHold and wasTap are false for an action that declared no hold at all.
	local plain = Nerve.new()
	plain:action("a")
	plain:press("a", 0)
	t.ok(not plain:isHold("a", 99), "an action with no hold threshold is never a hold")
	plain:release("a", 0.01)
	t.ok(not plain:wasTap("a"), "nor a tap")
	t.ok(plain:isHeld("a") == false, "and it is no longer held")
end
