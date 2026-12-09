import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lualike/lualike.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('build hook packages executable root and nested Lua bytecode', () async {
    final catalog = await rootBundle.load('build/lua/catalog.lua');
    final nested = await rootBundle.load(
      'build/lua/signal_garden/autoload.lua',
    );
    final bytes = catalog.buffer.asUint8List(
      catalog.offsetInBytes,
      catalog.lengthInBytes,
    );

    expect(bytes.take(4), orderedEquals(const <int>[0x1b, 0x4c, 0x75, 0x61]));
    expect(nested.lengthInBytes, greaterThan(8));

    final runtime = LuaBytecodeRuntime(gcPolicy: LuaGcPolicy.hostManaged);
    final chunk = await runtime.loadBytecode(bytes, moduleName: 'catalog.lua');
    final result = await runtime.callFunction(chunk, const <Object?>[]);

    expect(result, isNotNull);
  });
}
