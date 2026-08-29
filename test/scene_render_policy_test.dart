import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node/scene/flutter_scene_adapter.dart';
import 'package:node/scene/render_components.dart';

void main() {
  test('render policy applies recursively to imported node graphs', () {
    final root = Node(name: 'root');
    final child = Node(name: 'child');
    final leaf = Node(name: 'leaf');
    root.add(child);
    child.add(leaf);

    applySceneRenderPolicy(
      root,
      SceneRenderPolicy3d(
        frustumCulled: false,
        lightChannelMask: 0x05,
        shadowStatic: true,
        castsShadows: false,
      ),
    );

    for (final node in [root, child, leaf]) {
      expect(node.frustumCulled, isFalse);
      expect(node.lightChannelMask, 0x05);
      expect(node.shadowStatic, isTrue);
      expect(node.castsShadows, isFalse);
    }
  });

  test('non-recursive policy leaves imported descendants unchanged', () {
    final root = Node(name: 'root');
    final child = Node(name: 'child');
    root.add(child);

    applySceneRenderPolicy(
      root,
      SceneRenderPolicy3d(lightChannelMask: 1, recursive: false),
    );

    expect(root.lightChannelMask, 1);
    expect(child.lightChannelMask, 0xFF);
  });

  test('light channel masks reject values outside eight bits', () {
    expect(
      () => SceneRenderPolicy3d(lightChannelMask: 0x100),
      throwsRangeError,
    );
  });
}
