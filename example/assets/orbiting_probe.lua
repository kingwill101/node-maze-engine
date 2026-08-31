-- A complete visible actor attached recursively as reflected ECS data.
function ready(entity)
  Commands.add(entity, 'orbit_motion', {
    radius = 2.65,
    speed = 1.35,
    phase = 2.2,
  })
  Commands.apply_deferred()
  Scene.mesh(entity, {
    primitive = 'icosphere',
    width = 0.46,
    height = 0.46,
    depth = 0.46,
  })
  Scene.material(entity, {
    kind = 'physically_based',
    color = '#ffd56b',
    emissive = 1.8,
    emissive_color = '#ff7ad9',
    metallic = 0.45,
    roughness = 0.16,
  })
  entity_set_property(entity, 'probe_ready', true)
  entity_set_property(entity, 'probe_frames', 0)
end

function update(entity, delta)
  local frames = entity_get_property(entity, 'probe_frames')
  entity_set_property(entity, 'probe_frames', frames + 1)
end
