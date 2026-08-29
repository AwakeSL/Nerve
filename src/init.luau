--!strict
-- Nerve -- input conduction: contexts, actions, bindings, styles, buffering, sequences and holds.
--
-- ⚠⚠ BUFFERING, SEQUENCES, HOLDS AND CHORDS ARE ONE MECHANISM, NOT FOUR. Every one of them is an
-- input waiting for a state that will accept it -- buffering waits for a gate, a sequence waits for
-- its predecessor, a hold waits for time. Building them separately is how they end up disagreeing.
--
-- ⚠ The engine's Input Action System already does hardware-to-action with priority and sinking, and
-- this does not reimplement it. What IAS has no notion of is everything above.
--
-- ⚠ No engine here at all: the runtime is fed presses and releases with timestamps, which is what
-- lets an input system be tested without a device.

local Nerve = {}
Nerve.__index = Nerve

local KINDS = table.freeze({ button = true, axis = true, direction = true })

function Nerve.new(): any
	return setmetatable({
		actions = {},
		actionOrder = {},
		styles = {},
		styleOrder = {},
		activeStyle = nil,
		sequences = {},
		sequenceOrder = {},

		-- Live state, keyed by action name.
		pressedAt = {},
		releasedAt = {},
		held = {},
		unconsumed = {},

		-- Sequence progress: name -> { step, at }
		progress = {},
		emitted = {},

		counts = { presses = 0, releases = 0, takes = 0, expired = 0, sequenceHits = 0, sequenceResets = 0 },
	}, Nerve)
end

--- Declare an action. `buffer` is how long a press stays takeable; a NEGATIVE buffer is coyote
--- time -- the gate closed just before the press rather than after it.
function Nerve:action(name: string, spec: any?): any
	if type(name) ~= "string" or name == "" then
		error("an action needs a name", 2)
	end
	if self.actions[name] then
		error(("action '%s' is already declared"):format(name), 2)
	end
	local row = spec or {}
	local kind = row.kind or "button"
	if not KINDS[kind] then
		error(("action '%s' has kind '%s', which the runtime could not route"):format(name, tostring(kind)), 2)
	end
	if row.hold ~= nil and (type(row.hold) ~= "number" or row.hold < 0) then
		-- A hold that has already happened is a press, so a negative one is not a shorter hold --
		-- it is a different thing wearing the same field.
		error(("action '%s' has a negative hold"):format(name), 2)
	end
	self.actions[name] = {
		kind = kind,
		buffer = row.buffer or 0,
		hold = row.hold,
		chord = row.chord,
	}
	table.insert(self.actionOrder, name)
	return self
end

--- Declare a style: the same actions bound differently per device.
--- ⚠ A style may change HOW you say a thing, never WHAT you can say. A style naming an action no
--- other style has would make the game's vocabulary depend on the device.
function Nerve:style(name: string, bindings: { [string]: any }): any
	if type(name) ~= "string" or name == "" then
		error("a style needs a name", 2)
	end
	local unknown: { string } = {}
	for action in bindings do
		if self.actions[action] == nil then
			table.insert(unknown, action)
		end
	end
	if #unknown > 0 then
		table.sort(unknown)
		error(("style '%s' binds undeclared actions: %s"):format(name, table.concat(unknown, ", ")), 2)
	end
	self.styles[name] = bindings
	table.insert(self.styleOrder, name)
	if self.activeStyle == nil then
		self.activeStyle = name
	end
	return self
end

function Nerve:useStyle(name: string): any
	if self.styles[name] == nil then
		error(("style '%s' is not declared"):format(name), 2)
	end
	self.activeStyle = name
	return self
end

function Nerve:bindingFor(action: string): any
	local style = self.styles[self.activeStyle]
	return if style then style[action] else nil
end

--- Declare a sequence: steps pressed in order, each within `within` of the last.
function Nerve:sequence(name: string, spec: any): any
	if type(name) ~= "string" or name == "" then
		error("a sequence needs a name", 2)
	end
	if self.sequences[name] then
		error(("sequence '%s' is already declared"):format(name), 2)
	end
	local steps = spec.steps
	if type(steps) ~= "table" or #steps < 2 then
		error(("sequence '%s' needs at least two steps"):format(name), 2)
	end
	for _, step in steps do
		if self.actions[step] == nil then
			error(("sequence '%s' steps through '%s', which is not a declared action"):format(name, tostring(step)), 2)
		end
	end
	if type(spec.within) ~= "number" or spec.within <= 0 then
		-- An instant sequence is not a sequence: there would be no window to be inside.
		error(("sequence '%s' has a within of %s"):format(name, tostring(spec.within)), 2)
	end
	-- ⚠ Two sequences sharing their first two steps: the second could never be reached, because the
	-- first would always claim the advance. Refused rather than silently shadowed.
	for _, other in self.sequenceOrder do
		local existing = self.sequences[other]
		if existing.steps[1] == steps[1] and existing.steps[2] == steps[2] then
			error(("sequence '%s' shares its first two steps with '%s', so it could never be reached"):format(name, other), 2)
		end
	end
	self.sequences[name] = { steps = steps, within = spec.within }
	table.insert(self.sequenceOrder, name)
	return self
end

--- The player asked. ⚠ `now` is supplied rather than read: a package with its own clock is a
--- second clock, and here it would also be the clock a replay or a test could not control.
function Nerve:press(action: string, now: number)
	local row = self.actions[action]
	if row == nil then
		return
	end
	self.counts.presses += 1
	self.pressedAt[action] = now
	self.held[action] = true
	-- ⚠ Recorded as unconsumed even when nothing is waiting for it. That IS the buffer: the press
	-- exists until something takes it or its window passes.
	self.unconsumed[action] = now

	for _, name in self.sequenceOrder do
		local sequence = self.sequences[name]
		local at = self.progress[name]
		local step = if at then at.step else 0
		local expected = sequence.steps[step + 1]
		if expected == action then
			local inTime = at == nil or (now - at.at) <= sequence.within
			if not inTime then
				-- Too late: this press restarts the sequence rather than being dropped, so a slow
				-- first attempt does not eat the first press of the next one.
				self.counts.sequenceResets += 1
				step = 0
				expected = sequence.steps[1]
			end
			if expected == action then
				step += 1
				if step >= #sequence.steps then
					self.progress[name] = nil
					self.counts.sequenceHits += 1
					table.insert(self.emitted, { name = name, at = now })
				else
					self.progress[name] = { step = step, at = now }
				end
			end
		elseif at ~= nil and (now - at.at) > sequence.within then
			self.counts.sequenceResets += 1
			self.progress[name] = nil
		end
	end
end

function Nerve:release(action: string, now: number)
	if self.actions[action] == nil then
		return
	end
	self.counts.releases += 1
	self.releasedAt[action] = now
	self.held[action] = false
end

--- Is there an unconsumed press of this action available? ⚠⚠ IT CONSUMES. A buffered press must
--- fire once, not every frame the gate is open, and "peek then clear" is two calls a caller will
--- eventually get wrong in exactly one place.
function Nerve:take(action: string, now: number): boolean
	local row = self.actions[action]
	if row == nil then
		return false
	end
	local at = self.unconsumed[action]
	if at == nil then
		return false
	end
	self.counts.takes += 1
	local age = now - at
	local window = row.buffer
	if window >= 0 then
		if age > window then
			-- The window passed. Cleared here rather than left to rot, so a press from a minute ago
			-- cannot be taken by a gate that opens much later.
			self.unconsumed[action] = nil
			self.counts.expired += 1
			return false
		end
	else
		-- ⚠ COYOTE TIME: a negative window means the press may arrive AFTER the moment it applies
		-- to. `age` is then negative, and it is valid while it is no older than the window's width.
		if age > 0 or age < window then
			self.unconsumed[action] = nil
			self.counts.expired += 1
			return false
		end
	end
	self.unconsumed[action] = nil
	return true
end

--- The time of the press a `take` would consume. ⚠ THE PRESS, NOT THE TAKE. A buffered input
--- replayed at consume time is attributed to the wrong moment, and on a predicted system the
--- server then honours it at a different instant than the client did -- a desync with no error in
--- it.
function Nerve:takeAt(action: string): number?
	return self.unconsumed[action]
end

function Nerve:isHeld(action: string): boolean
	return self.held[action] == true
end

--- Has this action been held long enough to count as a hold rather than a tap?
function Nerve:isHold(action: string, now: number): boolean
	local row = self.actions[action]
	if row == nil or row.hold == nil then
		return false
	end
	if not self.held[action] then
		return false
	end
	local at = self.pressedAt[action]
	return at ~= nil and (now - at) >= row.hold
end

--- A tap is a press that was RELEASED before the hold threshold. ⚠ Only answerable after the
--- release: while the key is down it is not yet either, and reporting "tap" early is how a hold
--- gets its first frames stolen.
function Nerve:wasTap(action: string): boolean
	local row = self.actions[action]
	if row == nil or row.hold == nil then
		return false
	end
	local down, up = self.pressedAt[action], self.releasedAt[action]
	if down == nil or up == nil or up < down then
		return false
	end
	return (up - down) < row.hold
end

--- Are all of these held at once?
function Nerve:chord(actions: { string }): boolean
	for _, action in actions do
		if not self.held[action] then
			return false
		end
	end
	return #actions > 0
end

--- Sequences completed since the last drain.
function Nerve:drain(into: { any }?): { any }
	local out = into or {}
	table.clear(out)
	for _, entry in self.emitted do
		table.insert(out, entry)
	end
	table.clear(self.emitted)
	return out
end

--- Drop presses whose buffer window has passed. ⚠ Optional: `take` expires lazily on its own, and
--- this exists for a host that wants the counters to reflect reality without anything asking.
function Nerve:sweep(now: number)
	for action, at in self.unconsumed do
		local row = self.actions[action]
		if row and row.buffer >= 0 and (now - at) > row.buffer then
			self.unconsumed[action] = nil
			self.counts.expired += 1
		end
	end
	for name, at in self.progress do
		if (now - at.at) > self.sequences[name].within then
			self.progress[name] = nil
			self.counts.sequenceResets += 1
		end
	end
end

function Nerve:stats(): any
	local out = table.clone(self.counts)
	out.actions = #self.actionOrder
	out.styles = #self.styleOrder
	out.sequences = #self.sequenceOrder
	out.style = self.activeStyle
	return out
end

return Nerve
