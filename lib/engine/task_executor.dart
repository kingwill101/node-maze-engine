import 'dart:async';

import 'task_executor_stub.dart'
    if (dart.library.io) 'task_executor_io.dart'
    as platform;

bool get supportsTaskIsolates => platform.supportsTaskIsolates;

Future<T> runTaskIsolated<T>(FutureOr<T> Function() operation) =>
    platform.runTaskIsolated(operation);
