/// A compact generational identifier for an object in an ECS `World`.
///
/// The packed integer remains exactly representable by JavaScript, so entity
/// values can cross the Dart/Lua/web boundary without string conversion.
/// Generation zero preserves the familiar `1, 2, 3...` initial allocation.
extension type const Entity(int id) implements int {
  static const int generationStride = 0x100000000;
  static const int maxSafeGeneration = 0x1FFFFF;
  static const int maxSafeIndex = generationStride - 1;

  int get index => id % generationStride;
  int get generation => id ~/ generationStride;

  static Entity fromParts(int index, int generation) {
    if (index < 1 || index > maxSafeIndex) {
      throw RangeError.range(index, 1, maxSafeIndex, 'index');
    }
    if (generation < 0 || generation > maxSafeGeneration) {
      throw RangeError.range(generation, 0, maxSafeGeneration, 'generation');
    }
    return Entity(generation * generationStride + index);
  }
}
