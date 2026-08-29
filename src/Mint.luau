--!strict
-- Building the engine's Input Action System instances from Nerve's declarations.
--
-- ⚠ ADAPTER: the only file in the package that touches an engine, so everything the core does stays
-- provable without one.
--
-- ⚠⚠ `InputBinding:Fire`, NEVER `InputAction:Fire`. The latter is deprecated, and it is also the
-- one that does not carry Simulation Access -- a fired action with no binding is measurably far
-- less reactive than the stock controller, because the client waits to be TOLD its own input rather
-- than predicting it. That is not a style point; it is the difference between a predicted input and
-- one that costs a round trip.
--
-- ⚠ Suppression is `InputContext.Enabled`, and it is state the AUTHORITATIVE side must know. A
-- purely client-local write moves the disagreement to the client/server boundary instead of
-- removing it: the client predicts a stop while the server goes on resolving from the action it
-- still holds. Nerve exposes suppression; who owns it is the game's call.

local Mint = {}

local KIND_TO_TYPE: { [string]: string } = {
	button = "Bool",
	axis = "Direction1D",
	direction = "Direction2D",
}

--- Build an `InputContext` holding one `InputAction` per declared action, each with the bindings of
--- the active style.
---
--- ⚠ Returns the context and a per-action map. A caller keeping only the context would have to walk
--- children by name to fire anything, and a name walk is exactly what the declaration exists to
--- avoid.
function Mint.context(nerve: any, options: any?): (any, { [string]: any })
	local opts = options or {}
	local context = Instance.new("InputContext")
	context.Name = opts.name or "NerveContext"
	if opts.priority ~= nil then
		context.Priority = opts.priority
	end
	if opts.sink ~= nil then
		context.Sink = opts.sink
	end

	local actions: { [string]: any } = {}
	for _, name in nerve.actionOrder do
		local row = nerve.actions[name]
		local action = Instance.new("InputAction")
		action.Name = name
		local typeName = KIND_TO_TYPE[row.kind]
		if typeName then
			local enumItem = (Enum.InputActionType :: any)[typeName]
			if enumItem then
				action.Type = enumItem
			end
		end
		action.Parent = context

		local binding = nerve:bindingFor(name)
		if binding ~= nil then
			Mint.bind(action, binding)
		end
		actions[name] = action
	end

	if opts.parent ~= nil then
		context.Parent = opts.parent
	end
	return context, actions
end

--- Attach one binding to an action. A binding is a KeyCode name, or a table describing a
--- device-specific one.
---
--- ⚠ An action left with NO binding is the failure this whole package exists around, so it is worth
--- being explicit: it can still be fired, and firing it is what costs the round trip. A caller that
--- means "unbound on this device" should say so with a style that omits the action rather than by
--- leaving a binding nil and hoping.
function Mint.bind(action: any, binding: any): any?
	local made = Instance.new("InputBinding")
	made.Name = "Binding"
	if type(binding) == "string" then
		local keyCode = (Enum.KeyCode :: any)[binding]
		if keyCode then
			made.KeyCode = keyCode
		else
			local button = (Enum.UserInputType :: any)[binding]
			if button then
				made.UserInputType = button
			else
				made:Destroy()
				return nil
			end
		end
	elseif type(binding) == "table" then
		if binding.keyCode then
			made.KeyCode = (Enum.KeyCode :: any)[binding.keyCode]
		end
		if binding.userInputType then
			made.UserInputType = (Enum.UserInputType :: any)[binding.userInputType]
		end
		if binding.touch then
			-- A touch binding is a screen control the game owns; the binding exists so the action
			-- has one at all, and the control fires it.
			made.Name = tostring(binding.touch)
		end
	else
		made:Destroy()
		return nil
	end
	made.Parent = action
	return made
end

--- Re-bind every action from the active style. ⚠ PLANNED FROM THE FULL ACTION LIST, not from the
--- set that currently has overrides: a rebind planned from overrides silently drops an action whose
--- override was CLEARED, so it keeps its old key for ever and the settings screen shows the new one.
function Mint.rebind(nerve: any, actions: { [string]: any })
	for _, name in nerve.actionOrder do
		local action = actions[name]
		if action == nil then
			continue
		end
		for _, child in action:GetChildren() do
			if child:IsA("InputBinding") then
				child:Destroy()
			end
		end
		local binding = nerve:bindingFor(name)
		if binding ~= nil then
			Mint.bind(action, binding)
		end
	end
end

--- ⚠ `InputBinding:Fire`, not `InputAction:Fire`. Fires the action's first binding.
function Mint.fire(action: any, value: any?): boolean
	for _, child in action:GetChildren() do
		if child:IsA("InputBinding") then
			if value ~= nil then
				(child :: any):Fire(value)
			else
				(child :: any):Fire()
			end
			return true
		end
	end
	return false
end

return Mint
