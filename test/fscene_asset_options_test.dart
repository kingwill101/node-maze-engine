import 'package:flutter_scene/fscene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node/scene/flutter_scene_adapter.dart';

void main() {
  test('portable fscene streaming selects named or all lazy placeholders', () {
    final document = SceneDocument();
    for (final name in ['village', 'castle', 'eager']) {
      final node = document.createNode(name: name, root: true);
      if (name != 'eager') {
        node.instance = PrefabInstanceSpec(
          source: AssetRef('$name.fscene'),
          load: LoadPolicy.lazy,
        );
      }
    }
    final root = realizeScene(document);

    final named = selectFsceneLazySubtrees(
      root,
      names: const ['castle'],
      all: false,
    );
    expect(named.map((node) => node.name), ['castle']);

    final all = selectFsceneLazySubtrees(root, names: const [], all: true);
    expect(all.map((node) => node.name), containsAll(['village', 'castle']));
    expect(all.map((node) => node.name), isNot(contains('eager')));
  });
}
