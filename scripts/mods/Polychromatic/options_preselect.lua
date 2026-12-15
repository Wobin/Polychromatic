return function(mod, sources)
	local OPTIONS_VIEW = "dmf_options_view"
	local SOURCE_SELECTOR_ID = "source_selector"

	local function wielded_template_name()
		local player_manager = Managers.player
		local player = player_manager and player_manager:local_player_safe(1)
		local player_unit = player and player.player_unit
		local unit_data = player_unit and ScriptUnit.has_extension(player_unit, "unit_data_system")
		local visual_loadout = player_unit and ScriptUnit.has_extension(player_unit, "visual_loadout_system")
		local inventory = unit_data and unit_data:read_component("inventory")
		local slot = inventory and inventory.wielded_slot
		local template = slot and visual_loadout and visual_loadout:weapon_template_from_slot(slot)

		return template and template.name
	end

	local function group_of(template_name)
		for _, source in ipairs(sources) do
			for _, prefix in ipairs(source.weapons or {}) do
				if template_name:sub(1, #prefix) == prefix then
					return source.id .. "_group"
				end
			end
		end

		return nil
	end

	mod:hook(CLASS.UIManager, "open_view", function(func, self, view_name, ...)
		if view_name == OPTIONS_VIEW then
			local template_name = wielded_template_name()
			local group_id = template_name and group_of(template_name)

			if group_id then
				mod:set(SOURCE_SELECTOR_ID, group_id)
			end
		end

		return func(self, view_name, ...)
	end)
end
