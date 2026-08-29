import 'package:flutter_test/flutter_test.dart';
import 'package:node/scene/path_registry.dart';
import 'package:node/scene/render_components.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('named paths expose Flutter Scene arc-length and stable frames', () {
    final paths = ScenePathRegistry3d();
    final path = paths.define('lift_route', ScenePathKind.polyline, [
      Vector3(0, 0, 0),
      Vector3(3, 0, 0),
      Vector3(3, 4, 0),
    ]);

    expect(path.path.length, closeTo(7, 1e-9));
    expect(path.path.positionAtDistance(3), Vector3(3, 0, 0));
    final frame = path.path.frameAtDistance(5);
    expect(frame.position, Vector3(3, 2, 0));
    expect(frame.tangent.length, closeTo(1, 1e-9));
    expect(frame.normal.dot(frame.tangent), closeTo(0, 1e-9));
    expect(frame.binormal.dot(frame.tangent), closeTo(0, 1e-9));
  });

  test('defining an existing name hot-reloads and validates curves', () {
    final paths = ScenePathRegistry3d();
    paths.define('camera', ScenePathKind.polyline, [
      Vector3.zero(),
      Vector3(1, 0, 0),
    ]);
    final replacement = paths.define('camera', ScenePathKind.bezier, [
      Vector3.zero(),
      Vector3(1, 0, 0),
      Vector3(2, 1, 0),
      Vector3(3, 1, 0),
    ]);

    expect(paths.names, ['camera']);
    expect(paths.get('camera'), same(replacement));
    expect(
      () => paths.define('bad', ScenePathKind.bezier, [
        Vector3.zero(),
        Vector3.all(1),
      ]),
      throwsArgumentError,
    );
    expect(paths.remove('camera'), isTrue);
    expect(paths.contains('camera'), isFalse);
  });
}
