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

## Repository inspection finding

The checked-out `../lualike` workspace confirms that `lualike_rt` is currently
a standalone C ABI runtime for LLVM-compiled LuaLike IR. The Dart package's
`EngineMode` currently selects AST, IR, or Lua bytecode; it does not expose a
Zig runtime mode. `LualikeIrToLlvm` emits LLVM IR and documents that the native
runtime must be linked separately. Therefore this is not a drop-in replacement
for `LuaRuntime` or a Dart-only constructor flag. The integration needs a
compiled native artifact, a host/FFI bridge for Node's registered Lua libraries,
and a supported target/build path. The first deliverable is a small native
prototype and compatibility boundary; do not add a user-facing engine flag
until that prototype can execute an actual Node Lua behavior through its normal
interop surface.

The local sibling checkout is `../lualike` at commit `081001ea` and has a clean
working tree. It is not the exact revision Node currently consumes: `pubspec.lock`
resolves `lualike` 0.5.3 and `lualike_hooks` 0.2.1 from pub.dev, while the
sibling checkout declares `lualike` 0.5.2. Findings from the sibling checkout
must be checked against the locked package before changing engine behavior.

### Feasibility pass

The locked LuaLike 0.5.3 package includes `LualikeIrToLlvm` and an internal
`llvm_compile.dart` pipeline, but that pipeline is a host-side executable
compiler, not a Flutter runtime adapter. It imports private `package:lualike/src`
APIs, requires `zig`, `llc`, and `clang`, and currently hard-codes `/usr/bin/zig`
and an adjacent `../lualike_rt` directory. The Node checkout initially had Apple
Clang but no `llc` on PATH and no usable Zig installation. Zig 0.17.1 was
installed for this investigation; the local runtime source does not compile
with it because it uses outdated array initializers, pointer casts, platform
APIs, and standard-library types. The upstream history contains a Zig 0.16
compatibility fix, so the native prototype used the official Zig 0.16.0 toolchain.

`lualike_hooks` 0.2.1 compiles Lua assets to bytecode, Dart source, or embedded
bytecode. It has no LLVM/native artifact mode. The Dart `LuaGcPolicy.hostManaged`
setting applies to the Dart runtime; the standalone Zig runtime still owns its
native allocations and uses manual reference counting with `c_allocator`. It
does not satisfy the same memory-management contract.

The standalone Zig source and its checked-in C header also disagree about the
layout of `State` (the Zig source has `globals`, `print_fn`, `msg`, and `err`,
while the header has traceback fields). The code generator currently emits its
own Zig declarations to work around header drift. Do not use that header as a
stable FFI contract. The native path also lacks Node's registered Dart libraries,
LuaLike module loading, and a Flutter packaging story for desktop/mobile/web.

**Gate result:** do not add a Node runtime flag yet. The route is technically
plausible for ahead-of-time native scripts, but a small Dart FFI experiment
would currently depend on private LuaLike internals, mismatched ABI declarations,
and a runtime with different ownership semantics. First establish and publish a
versioned ABI plus a build-hook artifact mode against the exact locked LuaLike
revision. Then prototype a single ECS system and one Dart-exposed engine API on
macOS before claiming any target support. Keep Dart bytecode execution as the
only Node runtime path until that gate is met.

The investigation did complete a constrained toolchain proof: with a temporary
copy of the Zig runtime patched for Zig 0.16 and macOS clock APIs, LuaLike 0.5.3
lowered `local score = 19 * 23; return score` to LLVM IR, LLVM emitted an object,
Zig emitted a wrapper object, and a macOS dynamic library linked and returned
`437.0` to Dart through `dart:ffi`. This validates scalar call/return mechanics
only. It does not exercise Node ECS bindings or the normal runtime startup. The
unmodified runtime fails to compile for macOS because its OS clock functions use
`std.os.linux`; the temporary compatibility patch still hits a segmentation
fault when `lualike_newstate()` registers standard libraries. The arithmetic
proof avoided state creation and its temporary code and binaries were removed.
On this warm macOS arm64 run, the compatibility-patched release runtime dylib
was 576 KiB and took 4.50 s to build; LLVM lowering took 0.08 s, the Zig wrapper
object took 0.72 s, and the final Dart-loadable probe dylib was 33 KiB. The
compiler function object was 888 bytes and the Zig wrapper object was 2.9 MiB.
These are toolchain feasibility measurements only, not representative game
performance or production binary-size numbers.

| Target | Current evidence | Status |
| --- | --- | --- |
| macOS arm64 | Temporary compatibility-patched runtime built; scalar LLVM function called from Dart; normal `lualike_newstate()` crashes during stdlib registration | Prototype only |
| Linux arm64 | Temporary compatibility-patched runtime builds with Zig 0.16.0; not run on Linux | Build evidence only |
| iOS / Android | No Flutter native asset/build-hook integration | Unknown |
| Windows | No native build or ABI validation | Unknown |
| Web | No browser-compatible Zig runtime path in this pipeline | Unsupported by current prototype |

## Work

- [x] Inspect the upstream `lualike` repository's `pkgs/lualike_rt`: supported Zig version and
  targets, exported C ABI, allocator/GC ownership, error propagation,
  bytecode compatibility, FFI assumptions, and build/install instructions.
- [x] Create a minimal prototype that compiles one representative Lua function to
  LLVM IR, builds/links `lualike_rt`, invokes it from Dart, and exchanges values
  without Node engine bindings. Record binary size, build time, and target
  requirements. The scalar proof passed with temporary source fixes; standard
  state initialization remains a blocker for the next gate.
- [ ] Prototype the Node interop bridge for one real ECS-facing library function;
  establish whether Lua calls into Dart libraries can be represented safely
  through the C ABI and FFI.
- [x] Gate on semantic coverage: the C runtime currently models a bounded Lua value
  set and is not itself the full standard library, module loader, Dart bridge,
  or host-managed GC policy. List features the Zig path cannot yet preserve.
- [x] Record an initial runtime compatibility table for macOS, iOS, Android,
  Linux, Windows, and web. Do not assume a native Zig library can serve browser
  WebAssembly.
- [ ] Only after the prototype gate, add a runtime selection setting with the
  current Dart runtime as the default and Zig selected only by an explicit
  flag/configuration value.
- If a common adapter cannot preserve `LuaRuntime` and `Library` registrations,
  expose the Zig backend as a deliberately limited execution mode rather than
  pretending it is a drop-in runtime replacement.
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
