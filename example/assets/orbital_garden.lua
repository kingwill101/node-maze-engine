-- Lua supplies behavior while Dart owns the hot orbit simulation.
-- `orbit_motion` requires `local_transform`; adding it here installs both.
App.add_schedule('garden_ritual')
App.add_system('advance_ritual', 'garden_ritual', function(entity, delta)
  local ritual = Resource.init('lua_ritual', { elapsed = 0, ticks = 0 })
  ritual.elapsed = ritual.elapsed + delta
  ritual.ticks = ritual.ticks + 1
  Resource.insert('lua_ritual', ritual)
end)

function ready(entity)
  Commands.add(entity, 'orbit_motion', {
    radius = 4.7,
    speed = -0.52,
    phase = 1.2,
  })
  Resource.insert('lua_director', {
    name = 'verdant signal',
    online = true,
  })
end

function fixed_update(entity, delta)
  App.run_schedule('garden_ritual', entity, delta)
  if not World.has(entity, 'orbit_motion') then return end
  local orbit = World.get(entity, 'orbit_motion')
  if math.sin(orbit.phase * 2) > 0.995 then
    Event.send('garden_pulse', { intensity = 1.0 }, entity)
  end
end
