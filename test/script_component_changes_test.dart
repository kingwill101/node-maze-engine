import 'package:flutter_test/flutter_test.dart';
import 'package:node/engine/entity.dart';
import 'package:node/scripting/script_component_changes.dart';

void main() {
  test(
    'script component removal history is bounded and reports truncation',
    () {
      final changes = ScriptComponentChangeTracker(
        maxRetainedRemovalsPerComponent: 2,
      );
      for (var id = 1; id <= 4; id++) {
        final entity = Entity(id);
        changes.added(entity, 'temporary');
        changes.removed(entity, 'temporary');
      }

      expect(changes.retainedRemovals, 2);
      expect(changes.removedSince('temporary', 0), [
        const Entity(3),
        const Entity(4),
      ]);
      expect(changes.removalHistoryTruncatedSince('temporary', 0), isTrue);
      expect(
        changes.removalHistoryTruncatedSince('temporary', changes.tick),
        isFalse,
      );
      expect(
        () => ScriptComponentChangeTracker(maxRetainedRemovalsPerComponent: 0),
        throwsArgumentError,
      );
    },
  );
}
