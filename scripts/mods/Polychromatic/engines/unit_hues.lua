return function(mod, core, data_list)
	local murmur_preimage = core.murmur_preimage
	local HUES = 12
	local UNIT_MARK = "polychromatic_hue_unit"
	local SMOKE_TEMPLATE = "scripts/extension_systems/unit_templates/smoke_fog_unit_template"
	local THRESHOLD_SETTINGS = { mine = "shield_mine_damage_threshold", team = "shield_team_damage_threshold" }
	local UNITS = {}
	local SMOKE_UNITS = {}

	for _, data in ipairs(data_list) do
		for target, part in pairs({ [UNITS] = data.units, [SMOKE_UNITS] = data.smoke_units }) do
			for key, value in pairs(part) do
				if target[key] == nil then
					target[key] = value
				end
			end
		end
	end

	local ipairs = ipairs
	local math_floor = math.floor
	local string_format = string.format
	local string_match = string.match
	local tostring = tostring
	local type = type
	local Unit_alive = Unit.alive
	local Unit_debug_name = Unit.debug_name
	local Unit_get_data = Unit.get_data
	local Unit_set_data = Unit.set_data
	local Unit_set_material = Unit.set_material

	local _ready = {}
	local _failed = false
	local _names = {}
	local _entry_of = setmetatable({}, { __mode = "k" })
	local _applied = setmetatable({}, { __mode = "k" })
	local _owner = setmetatable({}, { __mode = "k" })
	local _attached = setmetatable({}, { __mode = "k" })
	local _marked = {}
	local _smoke_copies = setmetatable({}, { __mode = "k" })
	local _smoke_pending = false
	local _stock_names = {}
	local _threshold = { mine = 0, team = 0 }
	local _damaged_hue = {}
	local hues = {}

	local function stock_name(hex)
		local name = _stock_names[hex]

		if name == nil then
			name = murmur_preimage and murmur_preimage(hex) or false

			if name and Application.can_get_resource("material", name) ~= true then
				name = false
			end

			_stock_names[hex] = name
		end

		return name or nil
	end

	local function names_for(entry)
		local names = _names[entry]

		if not names then
			names = {}

			for i = 0, HUES - 1 do
				names[i] = string_format("%s%s_h%02d", entry.root, entry.material, i)
			end

			_names[entry] = names
		end

		return names
	end

	local function parts_of(entry)
		local parts = entry.parts

		if not parts then
			parts = { entry }
			entry.parts = parts
		end

		return parts
	end

	local function entry_for(unit)
		local entry = _entry_of[unit]

		if entry == nil then
			local id = string_match(tostring(Unit_debug_name(unit)), "%[(%x+)%]")

			entry = id and UNITS[id] or false
			_entry_of[unit] = entry
		end

		return entry
	end

	local function hue_index(hue)
		return math_floor(hue * HUES + 0.5) % HUES
	end

	local function wanted_index(entry, category, health)
		local profile = core.profile_for(entry.set, category)

		if not profile or not profile.show then
			return nil
		end

		local threshold = entry.gate and _threshold[category] or 0

		if threshold > 0 then
			local percent = health and health.current_health_percent and health:current_health_percent()

			if percent and percent * 100 < threshold then
				return hue_index(_damaged_hue[category] or 0)
			end
		end

		local mode = profile.mode

		if mode == "rainbow" then
			local phase = core.gameplay_time() * core.RAINBOW_CYCLES_PER_SECOND

			return hue_index(phase - math_floor(phase))
		elseif mode == "custom" then
			return hue_index(profile.hue or 0)
		end

		return nil
	end

	function hues.update(key, unit, owner_unit, health)
		if not unit or not Unit_alive(unit) then
			return
		end

		local entry = entry_for(unit)

		if not entry then
			return
		end

		local category = _owner[key]

		if not category then
			category = core.player_category(owner_unit or unit)
			_owner[key] = category
		end

		local index = wanted_index(entry, category, health)

		if index == nil or _applied[key] == index then
			return
		end

		local parts = parts_of(entry)

		for i = 1, #parts do
			local name = names_for(parts[i])[index]

			if not core.resource_ready(_ready, name, "material", name) then
				return
			end
		end

		_attached[unit] = entry

		for i = 1, #parts do
			Unit_set_material(unit, parts[i].slot, names_for(parts[i])[index])
		end

		_applied[key] = index

		return true
	end

	local function is_same_unit(unit)
		return Unit_alive(unit) and (not _marked[unit] or Unit_get_data(unit, UNIT_MARK) == true)
	end

	local function forget_unit(unit)
		_marked[unit] = nil
		_entry_of[unit] = nil
		_owner[unit] = nil
		_applied[unit] = nil
		_attached[unit] = nil
	end

	local function restore_parts(unit, entry)
		local parts = parts_of(entry)
		local restored = true

		for i = 1, #parts do
			local name = stock_name(parts[i].material)

			restored = name ~= nil and pcall(Unit_set_material, unit, parts[i].slot, name) and restored
		end

		return restored
	end

	function hues.restore()
		for unit, entry in pairs(_attached) do
			if not is_same_unit(unit) or restore_parts(unit, entry) then
				_attached[unit] = nil
			end
		end

		for key in pairs(_applied) do
			_applied[key] = nil
		end

		if hues.in_use() then
			mod:info("unit colour: package resources are still attached after restore")
		end
	end

	function hues.in_use()
		for _, list in ipairs({ _attached, _smoke_copies }) do
			for unit in pairs(list) do
				if is_same_unit(unit) then
					return true
				end

				list[unit] = nil
			end
		end

		return false
	end

	function hues.smoke_unit(unit_name, owner_unit)
		local smoke = SMOKE_UNITS[unit_name]

		if not smoke then
			return unit_name
		end

		local names = core.unit_slots(smoke.slots)
		local index = names and wanted_index(smoke, core.player_category(owner_unit), nil)
		local name = index and names[index + 1]

		if not name or not core.resource_ready(_ready, name, "unit", name) then
			return unit_name
		end

		return name
	end

	function hues.refresh()
		for _, category in ipairs({ "mine", "team" }) do
			local threshold = mod:get(THRESHOLD_SETTINGS[category])

			if mod:get("shield_" .. category .. "_damage_gate") ~= true then
				_threshold[category] = 0
			else
				_threshold[category] = type(threshold) == "number" and threshold or 50
			end

			local colour = mod:get("shield_" .. category .. "_damaged_colour")

			if type(colour) == "table" then
				_damaged_hue[category] = core.rgb_to_hsv((colour[2] or 0) / 255, (colour[3] or 0) / 255, (colour[4] or 0) / 255)
			else
				_damaged_hue[category] = 0
			end
		end
	end

	local function guarded(func, fallback, ...)
		if _failed then
			return fallback
		end

		local ok, result = pcall(func, ...)

		if not ok then
			_failed = true
			mod:info("unit colour disabled for this session: %s", core.with_traceback(result))

			return fallback
		end

		return result
	end

	local function recolour_unit(unit, owner_unit)
		if not Unit_alive(unit) then
			return false
		end

		if not _marked[unit] or not Unit_get_data(unit, UNIT_MARK) then
			for marked in pairs(_marked) do
				if not Unit_alive(marked) then
					forget_unit(marked)
				end
			end

			forget_unit(unit)
			Unit_set_data(unit, UNIT_MARK, true)
			_marked[unit] = true
		end

		if hues.update(unit, unit, owner_unit, nil) then
			return true
		end

		local entry = _attached[unit]

		if entry and wanted_index(entry, _owner[unit], nil) == nil and restore_parts(unit, entry) then
			_attached[unit] = nil
			_applied[unit] = nil

			return true
		end

		return false
	end

	function hues.recolour(unit, owner_unit)
		return guarded(recolour_unit, false, unit, owner_unit)
	end

	mod:hook_safe(CLASS.PsykerForceFieldUnitExtension, "update", function(self, unit)
		guarded(hues.update, nil, self, unit, self.owner_unit, self._health_extension)
	end)

	local function local_smoke_unit(func, unit_name, position, rotation, material, husk_unit_name, placed_on_unit, owner_unit, ...)
		local name, spawn_position, spawn_rotation = func(unit_name, position, rotation, material, husk_unit_name, placed_on_unit, owner_unit, ...)
		local spawn_name = guarded(hues.smoke_unit, name, name, owner_unit)

		_smoke_pending = spawn_name ~= name

		return spawn_name, spawn_position, spawn_rotation
	end

	local function husk_smoke_unit(func, session, object_id)
		local name, spawn_position, spawn_rotation = func(session, object_id)
		local owner_id = GameSession.game_object_field(session, object_id, "owner_unit_id")
		local spawner = Managers.state.unit_spawner
		local owner_unit = owner_id ~= NetworkConstants.invalid_game_object_id and spawner and spawner:unit(owner_id) or nil
		local spawn_name = guarded(hues.smoke_unit, name, name, owner_unit)

		_smoke_pending = spawn_name ~= name

		return spawn_name, spawn_position, spawn_rotation
	end

	local function remember_smoke(unit)
		if _smoke_pending and unit then
			_smoke_copies[unit] = true
		end

		_smoke_pending = false
	end

	core.after_boot("unit_hues", function()
		local smoke_template = require(SMOKE_TEMPLATE)

		mod:hook(smoke_template, "local_unit", local_smoke_unit)
		mod:hook(smoke_template, "husk_unit", husk_smoke_unit)
		mod:hook_safe(smoke_template, "local_init", remember_smoke)
		mod:hook_safe(smoke_template, "husk_init", remember_smoke)
	end)

	hues.refresh()

	return hues
end
