-- Lua supplies behavior while Dart owns the hot orbit simulation.
-- `orbit_motion` requires `local_transform`; adding it here installs both.
local function install_director()
Component.define('garden_director', { signal = 'verdant', samples = 0 })
Component.define('ritual_stamp', { tick = 0 })
local prefab_catalog = Prefab.load('assets/orbital_garden.prefabs.json')
Resource.insert('lua_prefab_asset_handle', prefab_catalog.handle)
Resource.insert('lua_prefab_asset_version', prefab_catalog.version)
Prefab.define('garden_orbiter', {
  extends = 'garden_orbiter_data',
  setup = function(orbiter)
    Scene.mesh(orbiter, {
      primitive = 'torus', width = 0.22, height = 0.22, depth = 0.22,
    })
    Scene.material(orbiter, {
      kind = 'physically_based', color = '#7cf6dc', emissive = 1.4,
      emissive_color = '#7cf6dc', metallic = 0.35, roughness = 0.2,
    })
  end,
})
Prefab.define('garden_orbiter_reverse', {
  extends = 'garden_orbiter_reverse_data',
  setup = function(orbiter)
    Scene.mesh(orbiter, {
      primitive = 'torus', width = 0.22, height = 0.22, depth = 0.22,
    })
    Scene.material(orbiter, {
      kind = 'physically_based', color = '#ff86d7', emissive = 1.4,
      emissive_color = '#ff86d7', metallic = 0.35, roughness = 0.2,
    })
  end,
})
-- A renderer-native component authored entirely as Lua data. Moving this
-- entity changes where the warm local atmosphere blends into the garden.
Prefab.define('garden_atmosphere_volume', {
  components = {
    scene_environment_volume = {
      shape = 'sphere', radius = 4.2, blend_distance = 1.4,
      priority = 2, weight = 0.75,
      settings = {
        exposure = 1.1, environment_intensity = 1.25,
        fog = true,
        fog_settings = {
          enabled = true, mode = 'exponential', density = 0.018,
          color = { x = 0.18, y = 0.08, z = 0.28 },
          sky_color_influence = 0.4,
        },
        bloom = true,
        bloom_settings = {
          enabled = true, intensity = 0.65, threshold = 0.75,
        },
        color_grading = {
          enabled = true, saturation = 1.08, temperature = 0.12,
        },
      },
    },
  },
})
App.add_schedule('garden_ritual')
App.add_system('advance_ritual', 'garden_ritual', {
  before = 'apply_ritual_commands',
  resource_writes = 'lua_ritual',
}, function(entity, delta)
  if Resource.get('lua_deferred_prefab_ids') == nil then
    local markers = Prefab.spawn_batch({
      { name = 'garden_ritual_marker', path = '/root/lua-markers/west', x = -1.6 },
      { name = 'garden_ritual_marker', path = '/root/lua-markers/center', x = 0 },
      { name = 'garden_ritual_marker', path = '/root/lua-markers/east', x = 1.6 },
    })
    Resource.insert('lua_deferred_prefab_ids', markers)
    Resource.insert('lua_deferred_prefab_count', #markers)
    Resource.insert('lua_deferred_prefab_reserved',
      not World.exists(markers[1]) and not World.exists(markers[2]) and
      not World.exists(markers[3]))
  end
  local ritual = Resource.init('lua_ritual', { elapsed = 0, ticks = 0 })
  ritual.elapsed = ritual.elapsed + delta
  ritual.ticks = ritual.ticks + 1
  Resource.insert('lua_ritual', ritual)
  Commands.add(entity, 'ritual_stamp', { tick = ritual.ticks })
  if ritual.ticks % 240 == 180 then
    local removals = {}
    for index, marker in ipairs(Resource.get('lua_deferred_prefab_ids') or {}) do
      removals[index] = { entity = marker, components = { 'ritual_stamp' } }
    end
    Commands.remove_batch(removals)
    Resource.insert('lua_deferred_prefab_removals',
      (Resource.get('lua_deferred_prefab_removals') or 0) + #removals)
  end
  if ritual.ticks % 240 == 0 then
    local markers = Resource.get('lua_deferred_prefab_ids')
    Commands.despawn_recursive_batch(markers)
    Resource.remove('lua_deferred_prefab_ids')
    Resource.remove('lua_deferred_prefab_visualized')
    Resource.remove('lua_deferred_prefab_decorated')
    Resource.insert('lua_deferred_prefab_live', false)
    Resource.insert('lua_deferred_prefab_path_ready', false)
    Resource.insert('lua_deferred_prefab_patched', false)
    Resource.insert('lua_deferred_prefab_unloads',
      (Resource.get('lua_deferred_prefab_unloads') or 0) + 1)
  end
end)
App.add_apply_deferred('apply_ritual_commands', 'garden_ritual', {
  before = 'decorate_markers',
})
App.add_system('decorate_markers', 'garden_ritual', {
  before = 'apply_marker_patches',
}, function(entity, delta)
  local markers = Resource.get('lua_deferred_prefab_ids')
  if markers == nil then return end
  local paths = {
    '/root/lua-markers/west', '/root/lua-markers/center',
    '/root/lua-markers/east',
  }
  local live, paths_ready = true, true
  for index, marker in ipairs(markers) do
    live = live and World.exists(marker)
    paths_ready = paths_ready and get_node(paths[index]) == marker
  end
  if live and Resource.get('lua_deferred_prefab_decorated') ~= true then
    local patches = {}
    for index, marker in ipairs(markers) do
      patches[index] = {
        entity = marker, components = { ritual_stamp = { tick = index } },
      }
    end
    Commands.add_batch(patches)
    Resource.insert('lua_deferred_prefab_decorated', true)
  end
  if live and Resource.get('lua_deferred_prefab_visualized') ~= true then
    local colors = { '#74f7dd', '#ffd56a', '#ff86d7' }
    for index, marker in ipairs(markers) do
      Scene.mesh(marker, {
        primitive = 'icosphere', width = 0.3, height = 0.3, depth = 0.3,
      })
      Scene.material(marker, {
        kind = 'physically_based', color = colors[index], emissive = 2.2,
        emissive_color = colors[index], metallic = 0.45, roughness = 0.16,
      })
    end
    Resource.insert('lua_deferred_prefab_visualized', true)
  end
  Resource.insert('lua_deferred_prefab_live', live)
  Resource.insert('lua_deferred_prefab_path_ready', paths_ready)
end)
App.add_apply_deferred('apply_marker_patches', 'garden_ritual', {
  before = 'observe_signal',
})
App.add_system('observe_signal', 'garden_ritual', {
  resource_writes = 'lua_director',
}, function(entity, delta)
  local director = Resource.get('lua_director')
  if director ~= nil then
    director.observed = true
    Resource.insert('lua_director', director)
  end
  Resource.insert('lua_ritual_visible', World.has(entity, 'ritual_stamp'))
  local markers = Resource.get('lua_deferred_prefab_ids')
  local patched = markers ~= nil
  for _, marker in ipairs(markers or {}) do
    patched = patched and World.has(marker, 'ritual_stamp')
  end
  Resource.insert('lua_deferred_prefab_patched', patched)
end)
App.add_system('inspect_orbits', 'fixed_update', {
  query = {
    fetch = { 'orbit_motion' },
    fetch_optional = { 'garden_director' },
    has = { 'garden_director' },
    any_of = {
      { all = { 'garden_director' } },
      { all = { 'local_transform' } },
    },
    unordered = true,
  },
  before = 'sample_director',
  resource_writes = 'lua_orbit_snapshot',
}, function(rows, delta)
  local snapshot = { count = #rows, directors = 0 }
  for _, row in ipairs(rows) do
    if row.has.garden_director then
      snapshot.directors = snapshot.directors + 1
    end
  end
  if #rows > 0 then
    snapshot.first_entity = rows[1].entity
    snapshot.first_radius = rows[1].components.orbit_motion.radius
  end
  Resource.insert('lua_orbit_snapshot', snapshot)
end)
App.add_system('sample_director', 'fixed_update', {
  query = { write = { 'garden_director' } },
}, function(rows, delta)
  for _, row in ipairs(rows) do
    local director = row.components.garden_director
    director.samples = director.samples + 1
  end
end)
App.add_system('receive_director_signal', 'fixed_update', {
  events = 'garden_awake',
  event_target = 'self',
  resource_writes = 'lua_targeted_signal',
}, function(entity, delta, events)
  if #events == 0 then return end
  Resource.insert('lua_targeted_signal', {
    count = #events,
    target = events[1].target,
    source = events[1].source,
    message = events[1].payload.message,
  })
end)
App.add_system('sample_frame_clock', 'update', {
  resource_writes = 'lua_frame_clock',
}, function(entity, delta)
  local clock = Resource.init('lua_frame_clock', { frames = 0, elapsed = 0 })
  clock.frames = clock.frames + 1
  clock.elapsed = clock.elapsed + delta
  Resource.insert('lua_frame_clock', clock)
end)
end

local garden_runtime_plugin = {
  name = 'orbital_garden.runtime',
  build = function()
    Resource.insert('lua_plugin_dependency_ready', true)
  end,
}

local garden_plugins = PluginGroup.new('orbital_garden.defaults', {
  {
    name = 'orbital_garden.director',
    dependencies = { garden_runtime_plugin },
    build = install_director,
    finish = function()
      Resource.insert('lua_plugin_finished', true)
    end,
    cleanup = function()
      Resource.insert('lua_plugin_cleaned', true)
    end,
  },
  {
    name = 'orbital_garden.verbose_diagnostics',
    build = function()
      Resource.insert('lua_verbose_diagnostics', true)
    end,
  },
})
garden_plugins = PluginGroup.disable(
  garden_plugins, 'orbital_garden.verbose_diagnostics'
)
App.add_plugin_group(garden_plugins)

function ready(entity)
  local installed_plugins = App.plugins()
  Resource.insert('lua_plugin_count', #installed_plugins)
  Resource.insert('lua_plugin_name', installed_plugins[1])
  local lore = Assets.load_text('orbital_garden/lore.txt')
  local seed_scene = SceneArchive.load('orbital_garden/seed.scene.json')
  local preload = Assets.group({lore, seed_scene})
  Assets.group_wait(preload)
  Resource.insert('lua_asset_group_progress', Assets.group_progress(preload))
  Assets.group_release(preload)
  local ownership = Assets.scope('orbital-garden')
  Assets.retain(ownership, lore)
  Assets.retain(ownership, seed_scene)
  Resource.insert('lua_asset_collection', Assets.collect_unused())
  local seed_instance = SceneArchive.instantiate(seed_scene, {
    path_prefix = '/root/lua-template',
  })
  local tracked_instance = SceneArchive.instance(seed_instance.id)
  Resource.insert('lua_scene_instance_id', seed_instance.id)
  Resource.insert('lua_scene_instance_size', #tracked_instance.entities)
  Resource.insert('lua_scene_asset_entity', seed_instance.entities[1])
  Resource.insert('lua_scene_asset_state', SceneArchive.state(seed_scene))
  Assets.scope_release(ownership)
  Resource.insert('lua_asset_lore', Assets.text_recursive(lore))
  Resource.insert('lua_asset_recursive_state', Assets.recursive_state(lore))
  Resource.insert('lua_asset_dependency_count', #Assets.dependencies(lore))
  local asset_events = Assets.events()
  Resource.insert('lua_asset_event_kind', asset_events[1].kind)
  local prefab_orbiters = {
    Prefab.instantiate(
      'garden_orbiter', '/root/lua-orbiters/forward', 0, 0, 0
    ),
    Prefab.instantiate(
      'garden_orbiter_reverse', '/root/lua-orbiters/reverse', 0, 0, 0
    ),
  }
  local atmosphere = Prefab.instantiate(
    'garden_atmosphere_volume', '/root/lua-atmosphere', 0, 1.4, 0
  )
  Resource.insert('lua_environment_volume', atmosphere)
  Resource.insert('lua_batch_orbiter_count', #prefab_orbiters)
  Resource.insert('lua_prefab_catalog', Prefab.names())
  Resource.insert(
    'lua_prefab_base',
    Prefab.inspect('garden_orbiter_reverse').extends
  )
  Commands.add(entity, 'garden_director', { signal = 'verdant', samples = 0 })
  Commands.add(entity, 'orbit_motion', {
    radius = 4.7,
    speed = -0.52,
    phase = 1.2,
  })
  Resource.insert('lua_director', {
    name = 'verdant signal',
    online = true,
  })
  Resource.insert('lua_schedule_plan', App.schedule_plan('garden_ritual'))
  Event.send_to('garden_awake', entity, {
    message = 'the archived garden is online',
  }, entity)
end

function fixed_update(entity, delta)
  App.run_schedule('garden_ritual', entity, delta)
  Resource.insert('lua_archetypes', World.archetypes())
  Resource.insert('lua_world_diagnostics', World.diagnostics())
  Resource.insert('lua_query_cache', World.query_cache())
  Resource.insert('lua_unique_director', World.query_single({
    with = { 'garden_director' },
  }))
  Resource.insert('lua_orbit_pair_count', #World.query_pairs({
    with = { 'orbit_motion' },
  }, 100))
  Resource.insert(
    'lua_schedule_diagnostic',
    App.schedule_diagnostics('garden_ritual')
  )
  Resource.insert('lua_director_location', World.location(entity))
  if not World.has(entity, 'orbit_motion') then return end
  local orbit = World.get(entity, 'orbit_motion')
  if math.sin(orbit.phase * 2) > 0.995 then
    Event.send('garden_pulse', { intensity = 1.0 }, entity)
  end
end
