/// A game-defined event sent from Lua through the engine event bus.
class LuaScriptEvent {
  const LuaScriptEvent({required this.name, this.source, this.payload});

  final String name;
  final int? source;
  final Object? payload;
}
