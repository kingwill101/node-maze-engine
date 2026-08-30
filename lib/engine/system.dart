import 'context.dart';

export 'context.dart';

/// A unit of native ECS work executed by an [EngineSchedule].
abstract interface class EngineSystem {
  void update(EngineContext context, double deltaSeconds);
}
