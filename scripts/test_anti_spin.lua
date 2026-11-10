--[[
	test_anti_spin.lua - Regression Test Suite for Passive & Pack Anti-Spin Locomotion
	Verifies sloped terrain lookahead, collisionbox y_min/width/height safety resolution,
	zero-displacement deflection dampening, step-down ballistic yaw stability, and
	pack follower tether/regroup synchronization.

	Author: SaKeL
	License: MIT
]]

local math = math

local current_gametime = 100.0
local world_nodes = {}
local nearby_objects = {}

local function node_key(x, y, z)
	return string.format("%d,%d,%d", x, y, z)
end

local function clear_world()
	world_nodes = {}
end

local function set_node(x, y, z, name)
	world_nodes[node_key(x, y, z)] = {name = name}
end

local core = {
	get_gametime = function()
		return current_gametime
	end,
	get_modpath = function(modname)
		if modname == "x_mob_core" then
			return "."
		end
		return nil
	end,
	registered_entities = {},
	registered_nodes = {
		["air"] = {walkable = false, buildable_to = true},
		["default:dirt_with_grass"] = {walkable = true},
		["default:dirt"] = {walkable = true},
		["default:sand"] = {walkable = true},
		["default:stone"] = {walkable = true},
		["default:bush_leaves"] = {walkable = true},
		["default:grass_3"] = {walkable = false, buildable_to = true},
		["default:water_source"] = {
			walkable = false,
			liquidtype = "source",
			groups = {water = 3, liquid = 3},
		},
	},
	get_node_or_nil = function(pos)
		local k = node_key(
			math.floor(pos.x + 0.5),
			math.floor(pos.y + 0.5),
			math.floor(pos.z + 0.5)
		)
		return world_nodes[k] or {name = "air"}
	end,
	get_node = function(pos)
		local k = node_key(
			math.floor(pos.x + 0.5),
			math.floor(pos.y + 0.5),
			math.floor(pos.z + 0.5)
		)
		return world_nodes[k] or {name = "air"}
	end,
	dir_to_yaw = function(dir)
		local atan = math.atan2 or math.atan
		return -atan(dir.x, dir.z)
	end,
	yaw_to_dir = function(yaw)
		return {x = -math.sin(yaw), y = 0, z = math.cos(yaw)}
	end,
	get_objects_inside_radius = function()
		return nearby_objects
	end,
	register_on_mods_loaded = function() end,
	register_globalstep = function() end,
	register_entity = function(name, def)
		_G.core.registered_entities[name] = def
	end,
	after = function(_delay, func) func() end,
	sound_play = function() return 1 end,
	sound_stop = function() end,
	log = function() end,
	get_translator = function() return function(s) return s end end,
	hash_node_position = function(pos)
		return node_key(
			math.floor(pos.x + 0.5),
			math.floor(pos.y + 0.5),
			math.floor(pos.z + 0.5)
		)
	end,
	line_of_sight = function() return true end,
	get_item_group = function(name, group)
		local def = _G.core.registered_nodes[name]
		if def and def.groups and def.groups[group] then
			return def.groups[group]
		end
		return 0
	end,
	settings = {
		get_bool = function(_self, _key, default) return default end,
		get = function(_self, _key) return nil end,
	},
}
_G.core = core
_G.minetest = core

local vector = {
	new = function(x, y, z)
		if type(x) == "table" then
			return {x = x.x or 0, y = x.y or 0, z = x.z or 0}
		end
		return {x = x or 0, y = y or 0, z = z or 0}
	end,
	distance = function(p1, p2)
		local dx = p1.x - p2.x
		local dy = p1.y - p2.y
		local dz = p1.z - p2.z
		return math.sqrt(dx * dx + dy * dy + dz * dz)
	end,
	direction = function(p1, p2)
		local dx = p2.x - p1.x
		local dy = p2.y - p1.y
		local dz = p2.z - p1.z
		local len = math.sqrt(dx * dx + dy * dy + dz * dz)
		if len < 0.0001 then return {x = 0, y = 0, z = 0} end
		return {x = dx / len, y = dy / len, z = dz / len}
	end,
	length = function(v)
		return math.sqrt((v.x or 0) * (v.x or 0) + (v.y or 0) * (v.y or 0) + (v.z or 0) * (v.z or 0))
	end,
	normalize = function(v)
		local len = math.sqrt((v.x or 0) * (v.x or 0) + (v.y or 0) * (v.y or 0) + (v.z or 0) * (v.z or 0))
		if len < 0.0001 then return {x = 0, y = 0, z = 0} end
		return {x = v.x / len, y = v.y / len, z = v.z / len}
	end,
	add = function(a, b)
		return {x = a.x + b.x, y = a.y + b.y, z = a.z + b.z}
	end,
	subtract = function(a, b)
		return {x = a.x - b.x, y = a.y - b.y, z = a.z - b.z}
	end,
	multiply = function(a, s)
		return {x = a.x * s, y = a.y * s, z = a.z * s}
	end,
	round = function(v)
		return {
			x = math.floor(v.x + 0.5),
			y = math.floor(v.y + 0.5),
			z = math.floor(v.z + 0.5),
		}
	end,
	equals = function(a, b)
		return a.x == b.x and a.y == b.y and a.z == b.z
	end,
}
_G.vector = vector

local tests_passed = 0
local tests_total = 0

local function assert_eq(actual, expected, msg)
	tests_total = tests_total + 1
	if actual == expected then
		tests_passed = tests_passed + 1
		print("  [PASS] " .. msg)
	else
		print(string.format("  [FAIL] %s: expected %s, got %s", msg, tostring(expected), tostring(actual)))
		os.exit(1)
	end
end

local function assert_true(val, msg)
	assert_eq(val == true, true, msg)
end

local function assert_false(val, msg)
	assert_eq(val == false or val == nil, true, msg)
end

local function assert_near(actual, expected, tolerance, msg)
	tests_total = tests_total + 1
	if math.abs(actual - expected) <= tolerance then
		tests_passed = tests_passed + 1
		print("  [PASS] " .. msg)
	else
		print(string.format("  [FAIL] %s: expected ~%s (+/-%s), got %s",
			msg, tostring(expected), tostring(tolerance), tostring(actual)))
		os.exit(1)
	end
end

print("==================================================")
print("  Running x_mob_core Anti-Spin Regression Tests")
print("==================================================")

local utils = dofile("./core/utils.lua")
local node_cache = dofile("./motor/node_cache.lua")

_G.x_mob_core = {
	utils = utils,
	node_cache = node_cache,
	emit = function() end,
	listen = function() end,
	events = {
		emit = function() end,
		listen = function() end,
	},
	animator = {
		play = function() end,
	},
	combat = {
		health_bar = {
			remove = function() end,
		},
	},
	fast_pathfinder = {
		find_path = function(_start, _target, _abilities, callback, _height)
			callback(nil)
		end,
	},
}

local doors = dofile("./motor/doors.lua")
local safety = dofile("./motor/safety.lua")
local mob_memory = dofile("./navigation/mob_memory.lua")
local locomotion = dofile("./motor/locomotion.lua")

_G.x_mob_core.doors = doors
_G.x_mob_core.safety = safety
_G.x_mob_core.mob_memory = mob_memory
_G.x_mob_core.locomotion = locomotion
_G.x_mob_core.navigation = {
	doors = doors,
	mob_memory = mob_memory,
}
_G.x_mob_core.motor = {
	doors = doors,
	safety = safety,
	locomotion = locomotion,
	node_cache = node_cache,
}

local squad = dofile("./pack/squad.lua")
local coordination = dofile("./pack/coordination.lua")
_G.x_mob_core.pack = {
	squad = squad,
	coordination = coordination,
	swarm = {step = function() end},
	shoal = {step = function() end},
}

local mob_ai = dofile("./motor/mob_ai.lua")
_G.x_mob_core.mob_ai = mob_ai
_G.x_mob_core.motor.mob_ai = mob_ai

local entity_wrapper = dofile("./lifecycle/entity_wrapper.lua")
_G.x_mob_core.entity_wrapper = entity_wrapper

local function make_mob(opts)
	opts = opts or {}
	local pos = opts.pos or {x = 0, y = 10.0, z = 0}
	local vel = opts.vel or {x = 0, y = 0, z = 0}
	local yaw = opts.yaw or 0
	local cbox = opts.collisionbox or {-0.35, -0.5, -0.35, 0.35, 0.9, 0.35}
	local ent = {
		name = opts.name or "x_mobs:nature_guardian_minion",
		hp = opts.hp or 20,
		walk_velocity = opts.walk_velocity or 2.0,
		run_velocity = opts.run_velocity or 3.5,
		max_angular_speed = opts.max_angular_speed or 4.0,
		stepheight = opts.stepheight or 1.1,
		fear_height = opts.fear_height or 3,
		wander_radius = opts.wander_radius or 12.0,
		collisionbox = cbox,
		initial_properties = {collisionbox = cbox},
		pack = opts.pack,
		pack_role = opts.pack and opts.pack.role or opts.pack_role,
		pack_leader_type = opts.pack and opts.pack.leader_type or opts.pack_leader_type,
		pack_max_followers = opts.pack and opts.pack.max_followers or opts.pack_max_followers,
		pack_regroup_distance = opts.pack_regroup_distance or 4.0,
		pack_leash_distance = opts.pack_leash_distance or 18.0,
		saved_data = {},
	}

	local obj = {
		is_valid = function() return true end,
		is_player = function() return false end,
		get_hp = function() return ent.hp end,
		get_pos = function() return {x = pos.x, y = pos.y, z = pos.z} end,
		set_pos = function(_, p) pos = {x = p.x, y = p.y, z = p.z} end,
		get_velocity = function() return {x = vel.x, y = vel.y, z = vel.z} end,
		set_velocity = function(_, v) vel = {x = v.x, y = v.y, z = v.z} end,
		get_yaw = function() return yaw end,
		set_yaw = function(_, y) yaw = y end,
		get_rotation = function() return {x = 0, y = yaw, z = 0} end,
		set_rotation = function(_, r) yaw = r.y or yaw end,
		set_acceleration = function() end,
		get_acceleration = function() return {x = 0, y = -9.81, z = 0} end,
		get_properties = function() return {collisionbox = cbox} end,
		set_properties = function() end,
		get_luaentity = function() return ent end,
	}
	ent.object = obj
	ent._cur_rot = {x = 0, y = yaw, z = 0}
	safety.init_abilities(ent)
	return ent, function(new_pos)
		pos = {x = new_pos.x, y = new_pos.y, z = new_pos.z}
	end
end

-- Verify foot and ground Y resolution across floating-point boundary jitter and custom y_min
do
	clear_world()
	node_cache.clear()
	set_node(0, 9, 0, "default:dirt_with_grass")
	set_node(0, 9, 1, "default:dirt_with_grass")

	local mob_half = make_mob({
		pos = {x = 0, y = 9.9999, z = 0},
		collisionbox = {-0.35, -0.5, -0.35, 0.35, 0.9, 0.35},
	})
	local foot_y, ground_y = safety.resolve_foot_and_ground_y({x = 0, y = 9.9999, z = 0}, mob_half.abilities)
	assert_eq(foot_y, 10, "y_min = -0.5 with pos.y = 9.9999 resolves foot_y = 10 without downward rounding")
	assert_eq(ground_y, 9, "y_min = -0.5 with pos.y = 9.9999 resolves ground_y = 9")

	local safe_half = safety.is_step_safe({x = 0, y = 9.9999, z = 0}, {x = 0, y = 0, z = 1}, mob_half.abilities)
	assert_true(safe_half, "Level walk remains safe under floating-point downward settling for y_min = -0.5")

	local mob_zero = make_mob({
		pos = {x = 0, y = 9.4999, z = 0},
		collisionbox = {-0.3, 0.0, -0.3, 0.3, 1.6, 0.3},
	})
	local z_foot, z_ground = safety.resolve_foot_and_ground_y({x = 0, y = 9.4999, z = 0}, mob_zero.abilities)
	assert_eq(z_foot, 10, "y_min = 0.0 with pos.y = 9.4999 resolves foot_y = 10")
	assert_eq(z_ground, 9, "y_min = 0.0 with pos.y = 9.4999 resolves ground_y = 9")

	local mob_bug = make_mob({
		pos = {x = 0, y = 9.7799, z = 0},
		collisionbox = {-0.35, -0.28, -0.35, 0.35, 0.5, 0.35},
	})
	local b_foot, b_ground = safety.resolve_foot_and_ground_y({x = 0, y = 9.7799, z = 0}, mob_bug.abilities)
	assert_eq(b_foot, 10, "y_min = -0.28 resolves foot_y = 10")
	assert_eq(b_ground, 9, "y_min = -0.28 resolves ground_y = 9")
end

-- Verify wide-mob lateral shoulder and tall-mob headroom clearance checks
do
	clear_world()
	node_cache.clear()
	for x = -2, 2 do
		for z = -1, 3 do
			set_node(x, 9, z, "default:dirt_with_grass")
		end
	end
	-- Place a lateral bush hedge at x = 1, y = 10..11, z = 1 that blocks a 1.5m wide boss
	set_node(1, 10, 1, "default:bush_leaves")
	set_node(1, 11, 1, "default:bush_leaves")

	local boss = make_mob({
		name = "x_mobs:nature_guardian",
		pos = {x = 0.4, y = 10.0, z = 0},
		collisionbox = {-0.75, -0.5, -0.75, 0.75, 2.7, 0.75},
	})
	assert_near(boss.abilities.half_width, 0.75, 0.001, "Nature Guardian half_width extracted as 0.75")
	assert_near(boss.abilities.mob_height, 3.2, 0.001, "Nature Guardian mob_height extracted as 3.2")

	local safe_shoulder, reason_shoulder = safety.is_step_safe(
		{x = 0.4, y = 10.0, z = 0}, {x = 0, y = 0, z = 1}, boss.abilities)
	assert_false(safe_shoulder, "Wide boss rejects step where lateral shoulder clips bush hedge")
	assert_eq(reason_shoulder, "wall", "Lateral shoulder obstruction reports wall reason")

	-- Clear lateral hedge and place a 2-block-high overhang at y = 12 (blocks 3.2m tall boss)
	set_node(1, 10, 1, "air")
	set_node(1, 11, 1, "air")
	set_node(0, 12, 1, "default:stone")
	node_cache.clear()

	local safe_tall, reason_tall = safety.is_step_safe(
		{x = 0.0, y = 10.0, z = 0}, {x = 0, y = 0, z = 1}, boss.abilities)
	assert_false(safe_tall, "3.2m tall boss rejects 2-node-high tunnel ceiling at foot_y + 2")
	assert_eq(reason_tall, "headroom", "Low ceiling obstruction reports headroom reason")
end

-- Verify downhill and uphill 1-block-per-node coastal terraces do not false-positive as cliffs
do
	clear_world()
	node_cache.clear()
	-- Build a continuous 1-block-per-node downhill slope along +Z: z=0 -> y=10, z=1 -> y=9, ..., z=6 -> y=4
	for z = -1, 8 do
		local gy = 10 - math.max(0, z)
		for x = -2, 2 do
			set_node(x, gy, z, "default:sand")
			set_node(x, gy - 1, z, "default:dirt")
		end
	end

	local walker, set_walker_pos = make_mob({
		pos = {x = 0, y = 11.0, z = 0},
		yaw = 0, -- +Z downhill
		fear_height = 3,
	})
	walker.wander_state = {
		timer = 4.0,
		is_moving = true,
		dir = {x = 0, y = 0, z = 1},
		yaw = 0,
		origin = {x = 0, y = 11.0, z = 0},
		deflections = 0,
		last_turn_pos = {x = 0, y = 11.0, z = 0},
	}

	local status = locomotion.handle_mob_wandering(walker, 0.1, walker.object:get_pos(), false)
	assert_true(status.moving, "Mob walks smoothly down 1-block-per-node sand terrace without false cliff deflection")
	assert_eq(walker.wander_state.deflections, 0, "Zero deflections on walkable 1-block downhill slope")
	assert_near(walker.wander_state.yaw, 0, 0.01, "Wander heading stays straight (+Z) down 1-block terrace")

	-- Test uphill along -Z from z=4 (ground y=6, mob y=7.0)
	set_walker_pos({x = 0, y = 7.0, z = 4})
	walker.object:set_yaw(math.pi)
	walker._cur_rot.y = math.pi
	walker.wander_state.yaw = math.pi
	walker.wander_state.dir = {x = 0, y = 0, z = -1}
	walker.wander_state.origin = {x = 0, y = 7.0, z = 4}
	local up_status = locomotion.handle_mob_wandering(walker, 0.1, walker.object:get_pos(), false)
	assert_true(up_status.moving, "Mob walks smoothly up 1-block-per-node terrace without false wall deflection")
	assert_eq(walker.wander_state.deflections, 0, "Zero deflections on walkable 1-block uphill slope")

	-- Verify a genuine 4-block sheer cliff ahead at z=1 still deflects safely
	clear_world()
	node_cache.clear()
	for x = -2, 2 do
		set_node(x, 10, -1, "default:dirt_with_grass")
		set_node(x, 10, 0, "default:dirt_with_grass")
		set_node(x, 5, 1, "default:dirt_with_grass")
		set_node(x, 5, 2, "default:dirt_with_grass")
	end
	set_walker_pos({x = 0, y = 11.0, z = 0})
	walker.object:set_yaw(0)
	walker._cur_rot.y = 0
	walker.wander_state = {
		timer = 4.0,
		is_moving = true,
		dir = {x = 0, y = 0, z = 1},
		yaw = 0,
		origin = {x = 0, y = 11.0, z = 0},
		deflections = 0,
		last_turn_pos = {x = 0, y = 11.0, z = 0},
	}
	locomotion.handle_mob_wandering(walker, 0.1, walker.object:get_pos(), false)
	assert_true(walker.wander_state.yaw ~= 0 or not walker.wander_state.is_moving,
		"Genuine >3-block sheer cliff still triggers hazard avoidance")

	-- Verify water shoreline at z=1 still deflects terrestrial mob
	clear_world()
	node_cache.clear()
	for x = -2, 2 do
		set_node(x, 10, -1, "default:sand")
		set_node(x, 10, 0, "default:sand")
		set_node(x, 10, 1, "default:water_source")
		set_node(x, 9, 1, "default:sand")
	end
	set_walker_pos({x = 0, y = 11.0, z = 0})
	walker.object:set_yaw(0)
	walker._cur_rot.y = 0
	walker.wander_state = {
		timer = 4.0,
		is_moving = true,
		dir = {x = 0, y = 0, z = 1},
		yaw = 0,
		origin = {x = 0, y = 11.0, z = 0},
		deflections = 0,
		last_turn_pos = {x = 0, y = 11.0, z = 0},
	}
	locomotion.handle_mob_wandering(walker, 0.1, walker.object:get_pos(), false)
	assert_true(walker.wander_state.yaw ~= 0 or not walker.wander_state.is_moving,
		"Water shoreline still deflects terrestrial mob during wandering")
end

-- Verify zero-displacement anti-spin guard when snagged on obstacles or adjacent mobs
do
	clear_world()
	node_cache.clear()
	for x = -3, 3 do
		for z = -3, 3 do
			set_node(x, 9, z, "default:dirt_with_grass")
		end
	end

	local snagged = make_mob({
		pos = {x = 0, y = 10.0, z = 0},
		yaw = 0,
	})
	local blocker_pos = {x = 0, y = 10.0, z = 0.8}
	local blocker_obj = {
		is_valid = function() return true end,
		get_pos = function() return blocker_pos end,
	}
	-- Simulate persistent object collision (two mobs pressed against each other without moving)
	snagged._moveresult = {
		touching_ground = true,
		collides = true,
		collisions = {
			{
				type = "object",
				object = blocker_obj,
				axis = "z",
				old_velocity = {x = 0, y = 0, z = 2.0},
				new_velocity = {x = 0, y = 0, z = 0},
			},
		},
	}
	snagged.wander_state = {
		timer = 4.0,
		is_moving = true,
		dir = {x = 0, y = 0, z = 1},
		yaw = 0,
		origin = {x = 0, y = 10.0, z = 0},
		deflections = 0,
		last_turn_pos = {x = 0, y = 10.0, z = 0},
		stuck_strikes = 0,
	}

	-- First blocked step deflects once; second immediate zero-displacement corner collision halts cleanly
	locomotion.handle_mob_wandering(snagged, 0.1, {x = 0, y = 10.0, z = 0}, false)
	assert_eq(snagged.wander_state.deflections, 1, "First object collision performs at most one deflection attempt")
	assert_true(snagged.wander_state.is_moving, "Mob tries single alternate heading before giving up")

	current_gametime = current_gametime + 0.1
	local d2 = snagged.wander_state.dir
	blocker_pos = {x = d2.x * 0.8, y = 10.0, z = d2.z * 0.8}
	snagged._moveresult = {
		touching_ground = true,
		collides = true,
		collisions = {
			{
				type = "object",
				object = blocker_obj,
				axis = (math.abs(d2.x) >= math.abs(d2.z)) and "x" or "z",
				old_velocity = {x = d2.x * 2.0, y = 0, z = d2.z * 2.0},
				new_velocity = {x = 0, y = 0, z = 0},
			},
		},
	}
	locomotion.handle_mob_wandering(snagged, 0.1, {x = 0, y = 10.0, z = 0}, false)
	assert_false(snagged.wander_state.is_moving,
		"Zero-displacement repeat collision halts mob immediately instead of spinning 90 -> 180")
	assert_eq(snagged.wander_state.stuck_strikes, 1, "Stuck strike recorded on zero-displacement stall")
	local bias_toward_blocked = mob_memory.evaluate_heading_bias(
		snagged, {x = 0, y = 0, z = 1}, {x = 0, y = 10.0, z = 0}
	)
	local bias_away = mob_memory.evaluate_heading_bias(
		snagged, {x = 0, y = 0, z = -1}, {x = 0, y = 10.0, z = 0}
	)
	assert_true(bias_toward_blocked < bias_away,
		"Blocked spot ahead penalized in mob_memory.evaluate_heading_bias so subsequent headings steer away")
end

-- Verify 1-block terrace step-down does not trigger ballistic yaw snap in mob_ai.update_navigation
do
	clear_world()
	node_cache.clear()
	for x = -2, 2 do
		for z = -2, 4 do
			set_node(x, 9, z, "default:dirt_with_grass")
		end
	end

	local stepper = make_mob({
		pos = {x = 0, y = 10.2, z = 0},
		vel = {x = 0, y = -1.2, z = -1.5}, -- stepping off a 1-block terrace with mild downward vy
		yaw = 0,
	})
	stepper._moveresult = {
		touching_ground = false,
		collides = false,
		collisions = {},
	}

	mob_ai.update_navigation(stepper, 0.05, nil, 1.0)
	local yaw_after = stepper.object:get_yaw()
	local yaw_diff = math.abs(yaw_after - 0)
	assert_true(yaw_diff < 0.5,
		"Mild step-down vertical velocity (-1.2) does not snap yaw 180 degrees via ballistic override")
end

-- Verify pack follower nearest-leader relinking, capped wander radius, and calm regroup arrival
do
	clear_world()
	node_cache.clear()
	for x = -15, 25 do
		for z = -15, 15 do
			set_node(x, 9, z, "default:dirt_with_grass")
		end
	end

	local foreign_leader = make_mob({
		name = "x_mobs:skull_king",
		pos = {x = 1, y = 10.0, z = 0},
		pack = {role = "leader", follower_type = "x_mobs:skull_lancer", max_followers = 3},
	})
	local far_leader = make_mob({
		name = "x_mobs:nature_guardian",
		pos = {x = 20, y = 10.0, z = 0},
		pack = {role = "leader", follower_type = "x_mobs:nature_guardian_minion", max_followers = 3},
	})
	local near_leader = make_mob({
		name = "x_mobs:nature_guardian",
		pos = {x = 3, y = 10.0, z = 0},
		pack = {role = "leader", follower_type = "x_mobs:nature_guardian_minion", max_followers = 3},
	})
	local follower, set_follower_pos = make_mob({
		name = "x_mobs:nature_guardian_minion",
		pos = {x = 0, y = 10.0, z = 0},
		wander_radius = 12.0,
		pack = {role = "member", leader_type = "x_mobs:nature_guardian", max_followers = 3},
	})

	-- Put foreign_leader (1m) and far_leader (20m) ahead of near_leader (3m) to verify species + distance filtering
	nearby_objects = {foreign_leader.object, far_leader.object, near_leader.object, follower.object}
	local linked = squad.relink_follower(follower, 32.0)
	assert_true(linked, "Follower successfully relinks to nearby Nature Guardian leader")
	assert_eq(follower.leader_obj, near_leader.object,
		"relink_follower ignores closer foreign-species leader and selects nearest matching leader")

	-- Step follower inside leash and verify _effective_wander_radius is capped below 8.0m regroup trigger
	mob_ai.step_wander_or_idle(follower, 0.1, "walk", "idle")
	assert_eq(follower._effective_wander_radius, 6.0,
		"Pack follower _effective_wander_radius capped to 6.0m inside 8.0m regroup trigger")

	-- Simulate follower separated to 9.5m with active outward wander_state, then arriving at <= 4.0m
	set_follower_pos({x = -6.5, y = 10.0, z = 0}) -- 9.5m from near_leader at x=3
	follower.wander_state = {
		timer = 4.0,
		is_moving = true,
		dir = {x = -1, y = 0, z = 0},
		yaw = math.pi * 0.5, -- outward -X
		origin = {x = 3, y = 10.0, z = 0},
		deflections = 0,
	}
	mob_ai.step_wander_or_idle(follower, 0.1, "walk", "idle")
	assert_eq(follower.state, "regrouping", "Separated follower enters regrouping state cleanly")
	assert_false(follower.wander_state.is_moving,
		"Entering regrouping clears stale outward wander_state.is_moving")

	-- Move follower within regroup_dist (<= 4.0m of near_leader at x=3) and complete regroup
	set_follower_pos({x = 0.0, y = 10.0, z = 0})
	follower.object:set_velocity({x = 2.5, y = 0, z = 0})
	local still_regrouping = coordination.step_regroup(follower, 0.1, "walk", 1.25)
	assert_false(still_regrouping, "step_regroup completes when follower reaches <= 4.0m of leader")
	assert_eq(follower.state, "idle", "Follower transitions to calm idle state upon arrival")
	assert_false(follower.wander_state.is_moving,
		"Follower arrival keeps wander_state.is_moving false so it does not spin 180 degrees back out")
	local arrived_vel = follower.object:get_velocity()
	assert_near(arrived_vel.x, 0.0, 0.001, "Follower horizontal velocity halted upon regroup arrival")
end

print("==================================================")
print(string.format("  Anti-Spin Regression Summary: %d / %d Passed (100.0%%)", tests_passed, tests_total))
print("==================================================")
