# 01 — Opt-in LuaLike Zig runtime

## Goal

Evaluate LuaLike's Zig-based `lualike_rt` backend as an optional runtime for
gameplay scripts. Keep the existing Dart runtime available and selectable until
behavior, platform coverage, performance, and packaging are proven.

LuaLike's public package documentation describes a Zig-based runtime backend,
LLVM lowering that links `liblualike_rt.a`, runtime engine selection, and a
workspace that includes `lualike_rt` as a support/internal package. Treat the
runtime's source/build interface as version-sensitive and verify it against the
upstream repository and the exact package revision before integrating it.

## Work

- Inspect the upstream `lualike_rt` repository: supported Zig version and
  targets, exported C ABI, allocator/GC ownership, error propagation,
  bytecode compatibility, FFI assumptions, and build/install instructions.
- Record a runtime compatibility table for macOS, iOS, Android, Linux, Windows,
  and web. Do not assume a native Zig library can serve browser WebAssembly.
- Add a runtime selection setting with the current Dart runtime as the default
  and Zig selected only by an explicit flag/configuration value.
- Keep both runtimes behind one adapter so game code and engine libraries use
  the same `LuaRuntime` contract and LuaLike `Library` registrations.
- Define fallback behavior: explicit Zig selection should report unavailable or
  incompatible runtime clearly; automatic fallback should be opt-in and
  observable so performance measurements do not silently change backend.
- Run the same conformance suite against both backends: values and tables,
  closures/upvalues, coroutines if supported, errors/stack traces, file/process
  APIs, `lualike_hooks` bytecode, exposed Dart APIs, and GC policy.
- Benchmark startup, warm call throughput, representative ECS Lua systems,
  allocations, memory, and GC pauses. Compare debug and release builds.
- Test packaging through Flutter desktop/mobile build hooks; isolate Zig
  binaries and generated artifacts from web builds.

## Exit criteria

- The backend can be selected explicitly and default behavior remains unchanged.
- Backend availability and ABI failures produce actionable diagnostics.
- Conformance tests pass on every platform claimed as supported.
- Benchmarks show representative improvements and include transfer/interop
  costs; no speedup claim relies only on a synthetic loop.
- The existing backend remains available until the new runtime passes the
  project's release criteria and receives a separate migration decision.
