-- A regular package module: the Dart host discovers this dependency solely
-- from game.lua and installs it into every VM belonging to Signal Garden.
return {
  package_label = 'SIGNAL GARDEN · LUA MODULE GRAPH',
  pulse_seconds = 4,
  sentinel_state = 'module_listening',
}
