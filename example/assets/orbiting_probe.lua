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
  Scene.mesh_particles(entity, {
    max_particles = 72,
    rate = 18,
    lifetime = 1.4,
    shape = 'sphere',
    shape_radius = 0.18,
    size = 0.065,
    start_speed = { kind = 'uniform', min = 0.18, max = 0.7 },
    gravity = { 0, -0.08, 0 },
    color_over_life = {
      { time = 0, color = '#fff3a8ff' },
      { time = 1, color = '#ff66cc00' },
    },
    geometries = { 'icosphere', 'box' },
    facing = 'camera',
    seed = 27,
  })
  Scene.trail(entity, {
    width = 0.11,
    lifetime = 1.15,
    min_vertex_distance = 0.035,
    max_points = 80,
  })
  Scene.light(entity, {
    kind = 'point',
    color = '#ff89df',
    intensity = 5.5,
    range = 4.2,
    falloff_exponent = 2.2,
  })
  entity_set_property(entity, 'probe_ready', true)
  entity_set_property(entity, 'probe_frames', 0)
end

function update(entity, delta)
  local frames = entity_get_property(entity, 'probe_frames')
  entity_set_property(entity, 'probe_frames', frames + 1)
end
