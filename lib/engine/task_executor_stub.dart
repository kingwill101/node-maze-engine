import 'dart:async';

const supportsTaskIsolates = false;

Future<T> runTaskIsolated<T>(FutureOr<T> Function() operation) =>
    Future<T>.sync(operation);
