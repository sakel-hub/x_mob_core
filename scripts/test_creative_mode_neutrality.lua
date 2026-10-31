--[[
	test_creative_mode_neutrality.lua - Test Suite for Creative Mode Neutrality
	Validates:
	1. utils.is_creative_player helper detection via is_creative_enabled and privs
	2. mob_ai.scan_for_player ignores unprovoked creative players
	3. mob_ai.scan_for_player targets survival players normally
	4. mob_ai.scan_for_player targets provoked creative players
	5. combat_handler.handle_punch marks attacking creative player in _provoked_by and sets target
	6. Pack coordination propagates _provoked_by to rallied followers and alerted allies
	7. entity_wrapper de-escalates unprovoked creative players during core step
	8. shooter.is_valid_target ignores unprovoked creative players and accepts provoked ones
	9. Setting toggle x_mob_core.creative_peaceful = false restores full aggro on creative players
]]

local math = math

local settings_store = {}
local privs_store = {}
local creative_enabled_store = {}

local core = {
	get_modpath = function(mod)
		if mod == "x_mob_core" then
			local f = io.open("core/utils.lua", "r")
			if f then
				f:close()
				return "."
			end
			return "mods/x_mob_core"
		end
		return nil
	end,
	registered_entities = {},
	registered_nodes = {},
	get_objects_inside_radius = function(_pos, _radius)
		return {}
	end,
	log = function() end,
	serialize = function() return "{}" end,
	deserialize = function() return {} end,
	settings = {
		get = function(_self, key) return settings_store[key] end,
		get_bool = function(_self, key, default)
			if settings_store[key] ~= nil then
				return settings_store[key]
			end
			return default
		end,
		set = function(_self, key, val) settings_store[key] = val end,
	},
	register_entity = function() end,
	register_globalstep = function() end,
	get_timeofday = function() return 0.5 end,
	sound_play = function() end,
	add_particlespawner = function() end,
	add_entity = function() return nil end,
	after = function(_t, fn) fn() end,
	get_gametime = function() return 100 end,
	get_us_time = function() return 1000000 end,
	dir_to_yaw = function() return 0 end,
	get_node_or_nil = function() return {name = "air"} end,
	get_node = function() return {name = "air"} end,
	hash_node_position = function(pos) return string.format("%d,%d,%d", pos.x, pos.y, pos.z) end,
	pos_to_string = function(p) return string.format("(%d,%d,%d)", p.x, p.y, p.z) end,
	line_of_sight = function() return true end,
	is_creative_enabled = function(name)
		if creative_enabled_store[name] ~= nil then
			return creative_enabled_store[name]
		end
		return false
	end,
	check_player_privs = function(name, privs)
		local p = privs_store[name] or {}
		for k, v in pairs(privs) do
			if v and not p[k] then return false end
		end
		return true
	end,
	get_connected_players = function()
		return {}
	end,
}
_G.core = core
_G.minetest = core

local vector = {
	distance = function(p1, p2)
		local dx = p1.x - p2.x
		local dy = p1.y - p2.y
		local dz = p1.z - p2.z
		return math.sqrt(dx * dx + dy * dy + dz * dz)
	end,
	direction = function(p1, p2)
		local d = math.sqrt((p2.x - p1.x)^2 + (p2.y - p1.y)^2 + (p2.z - p1.z)^2)
		if d == 0 then return {x = 0, y = 0, z = 0} end
		return {x = (p2.x - p1.x)/d, y = (p2.y - p1.y)/d, z = (p2.z - p1.z)/d}
	end,
}
_G.vector = vector

local base_path = core.get_modpath("x_mob_core") .. "/"

local utils = dofile(base_path .. "core/utils.lua")
local factions = dofile(base_path .. "combat/factions.lua")

-- Mock global x_mob_core for coordination, combat_handler, and entity_wrapper
_G.x_mob_core = {
	are_allies = factions.are_allies,
	are_enemies = factions.are_enemies,
	registered_mobs = {},
	emit = function() end,
	events = {
		listen = function() end,
	},
	motor = {
		safety = {
			check_in_liquid = function() return false end,
		},
	},
	animator = {
		play = function() end,
	},
	get_damage_multiplier = function() return 1.0 end,
	get_attack_multiplier = function() return 1.0 end,
	get_knockback_resilience = function() return 0.0 end,
	get_speed_multiplier = function() return 1.0 end,
	get_thorns = function() return nil end,
	clear_status_effects = function() end,
	has_status_effect = function() return false end,
	get_status_effects = function() return {} end,
	cleanse_debuffs = function() return 0 end,
	dispel_buffs = function() return 0 end,
	apply_buff = function() return false end,
	check_crystallize_shatter = function() return nil end,
}

local coordination = dofile(base_path .. "pack/coordination.lua")
local combat_handler = dofile(base_path .. "lifecycle/combat_handler.lua")
local shooter = dofile(base_path .. "combat/shooter.lua")
local mob_ai = dofile(base_path .. "motor/mob_ai.lua")
local entity_wrapper = dofile(base_path .. "lifecycle/entity_wrapper.lua")


print("=== Running Creative Mode Neutrality Test Suite ===")

-- Helper to create mock player ObjectRef
local function create_mock_player(name, pos, hp, is_creative)
	creative_enabled_store[name] = is_creative
	local p = {
		_name = name,
		_pos = {x = pos.x, y = pos.y, z = pos.z},
		_hp = hp or 20,
		is_player = function() return true end,
		is_valid = function() return true end,
		get_player_name = function() return name end,
		get_pos = function(s) return s._pos end,
		get_hp = function(s) return s._hp end,
	}
	return p
end

-- 1. Test utils.is_creative_player helper
local p_surv = create_mock_player("Alice", {x = 0, y = 0, z = 0}, 20, false)
local p_creat = create_mock_player("Bob", {x = 5, y = 0, z = 0}, 20, true)
local p_priv = create_mock_player("Charlie", {x = 10, y = 0, z = 0}, 20, false)
privs_store["Charlie"] = {creative = true}

assert(utils.is_creative_player(p_surv) == false, "Survival player must not be creative")
assert(utils.is_creative_player(p_creat) == true, "Creative player via is_creative_enabled must be detected")
assert(utils.is_creative_player(p_priv) == true, "Creative player via priv must be detected")
assert(utils.is_creative_player(nil) == false, "nil is not creative player")
print("  [PASS] 1. utils.is_creative_player helper verified")

-- 2. Test mob_ai.scan_for_player ignores unprovoked creative players but targets survival players
local mob_entity = {
	object = {
		get_pos = function() return {x = 0, y = 0, z = 0} end,
		is_valid = function() return true end,
	},
	aggro_radius = 16.0,
	eye_offset = 1.5,
}

-- Setup connected players: Bob (creative, unprovoked) and Alice (survival)
core.get_connected_players = function()
	return {p_creat, p_surv}
end

local target = mob_ai.scan_for_player(mob_entity, 16.0)
assert(target == p_surv, "Mob should ignore unprovoked creative player Bob and target survival player Alice")
print("  [PASS] 2. scan_for_player ignores unprovoked creative players and targets survival players")

-- If only creative unprovoked players are nearby:
core.get_connected_players = function()
	return {p_creat}
end
local target_none = mob_ai.scan_for_player(mob_entity, 16.0)
assert(target_none == nil, "Mob must return nil when only unprovoked creative players are in range")
print("  [PASS] 3. scan_for_player returns nil when all nearby players are unprovoked creative")

-- 3. Test mob_ai.scan_for_player targets provoked creative players
mob_entity._provoked_by = {Bob = true}
local target_provoked = mob_ai.scan_for_player(mob_entity, 16.0)
assert(target_provoked == p_creat, "Mob should target creative player Bob when provoked")
mob_entity._provoked_by = nil
print("  [PASS] 4. scan_for_player targets provoked creative players")

local function make_mock_mob(name, pos)
	local mob_ent = {
		name = name or "test_mob",
		state = "idle",
		target = nil,
		hp = 100,
		hp_max = 100,
		is_dead = false,
		path_state = { timer = 0 },
	}
	local obj = {
		_pos = pos or {x = 0, y = 0, z = 0},
	}
	obj.is_player = function() return false end
	obj.is_valid = function() return true end
	obj.get_pos = function(self) return {x = self._pos.x, y = self._pos.y, z = self._pos.z} end
	obj.get_luaentity = function() return mob_ent end
	obj.get_velocity = function() return {x = 0, y = 0, z = 0} end
	obj.set_velocity = function() end
	obj.get_armor_groups = function() return {fleshy = 100} end
	obj.set_armor_groups = function() end
	obj.set_properties = function() end
	obj.get_properties = function()
		return { textures = {"test.png"}, collisionbox = {-0.3, 0, -0.3, 0.3, 1.8, 0.3} }
	end
	obj.get_texture_mod = function() return "" end
	obj.set_texture_mod = function() end
	obj.set_hp = function(_, h) mob_ent.hp = h end
	obj.add_velocity = function() end
	obj.set_acceleration = function() end
	obj.get_children = function() return {} end
	obj.get_animations = function() return {} end
	obj.set_animation = function() end
	obj.play_animation = function() end
	obj.set_animation_frame_speed = function() end
	obj.get_yaw = function() return 0 end
	mob_ent.object = obj
	return mob_ent, obj
end

-- 4. Test combat_handler.handle_punch marks attacking creative player in _provoked_by
local test_mob, _ = make_mock_mob("test_mob")
local def = {}

combat_handler.handle_punch(test_mob, p_creat, 1.0, {damage_groups = {fleshy = 5}}, {x = 0, y = 0, z = 1}, 5, def)
assert(test_mob.target == p_creat, "Mob must set target to attacking creative player")
assert(test_mob._provoked_by ~= nil and test_mob._provoked_by["Bob"] == true,
	"Mob must mark attacking player in _provoked_by")
print("  [PASS] 5. combat_handler.handle_punch marks attacker in _provoked_by and retaliates")

-- 5. Test pack coordination propagates _provoked_by
local pack_member_ent, pack_member_obj = make_mock_mob("test_mob", {x = 1, y = 0, z = 0})
local leader_mob, _ = make_mock_mob("test_mob", {x = 0, y = 0, z = 0})
leader_mob.pack_followers = {pack_member_obj}
leader_mob._provoked_by = {Bob = true}

coordination.rally_followers(leader_mob, p_creat)
assert(pack_member_ent.target == p_creat, "Pack member must acquire target from rallied leader")
assert(pack_member_ent._provoked_by and pack_member_ent._provoked_by["Bob"] == true,
	"Pack member must inherit _provoked_by from leader")
print("  [PASS] 6. Pack coordination propagates _provoked_by to pack members")

-- 6. Test entity_wrapper de-escalates unprovoked creative players during core step
local deescalate_mob, _ = make_mock_mob("test_mob")
deescalate_mob.state = "combat"
deescalate_mob.target = p_creat
deescalate_mob._provoked_by = nil -- NOT provoked (e.g. switched to creative or assigned by error)

entity_wrapper.handle_core_step(deescalate_mob, 0.1, {})
assert(deescalate_mob.target == nil, "entity_wrapper must drop unprovoked creative target")
assert(deescalate_mob.state == "idle", "entity_wrapper must reset state to idle upon de-escalation")
print("  [PASS] 7. entity_wrapper de-escalates unprovoked creative targets to idle")

-- When provoked, target remains intact:
local provoked_step_mob, _ = make_mock_mob("test_mob")
provoked_step_mob.state = "combat"
provoked_step_mob.target = p_creat
provoked_step_mob._provoked_by = {Bob = true}

entity_wrapper.handle_core_step(provoked_step_mob, 0.1, {})
assert(provoked_step_mob.target == p_creat, "entity_wrapper must maintain target for provoked creative players")
print("  [PASS] 8. entity_wrapper maintains target for provoked creative players")

-- 7. Test shooter.is_valid_target
local shooter_mob = {
	object = {
		get_pos = function() return {x = 0, y = 0, z = 0} end,
		is_valid = function() return true end,
	},
	_provoked_by = nil,
}
assert(shooter.is_valid_target(shooter_mob, p_surv) == true, "Shooter must consider survival players valid targets")
assert(shooter.is_valid_target(shooter_mob, p_creat) == false, "Shooter must ignore unprovoked creative players")

shooter_mob._provoked_by = {Bob = true}
assert(shooter.is_valid_target(shooter_mob, p_creat) == true,
	"Shooter must consider provoked creative players valid targets")
print("  [PASS] 9. shooter.is_valid_target ignores unprovoked creative players and targets provoked ones")

-- 8. Test setting toggle: when x_mob_core.creative_peaceful = false, mobs target creative players without provocation
settings_store["x_mob_core.creative_peaceful"] = false
core.get_connected_players = function() return {p_creat} end
local unpeaceful_mob = {
	object = {
		get_pos = function() return {x = 0, y = 0, z = 0} end,
		is_valid = function() return true end,
	},
	aggro_radius = 16.0,
	eye_offset = 1.5,
	_provoked_by = nil,
}
local target_unpeaceful = mob_ai.scan_for_player(unpeaceful_mob, 16.0)
assert(target_unpeaceful == p_creat,
	"When creative_peaceful = false, creative players must be targeted without provocation")
settings_store["x_mob_core.creative_peaceful"] = nil
print("  [PASS] 10. Setting toggle x_mob_core.creative_peaceful = false restores full aggro")

print("\n=== ALL CREATIVE MODE NEUTRALITY TESTS PASSED SUCCESSFULLY! ===")

