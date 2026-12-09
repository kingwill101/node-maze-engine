import 'dart:async';
import 'dart:isolate';

const supportsTaskIsolates = true;

Future<T> runTaskIsolated<T>(FutureOr<T> Function() operation) =>
    Isolate.run(operation);
