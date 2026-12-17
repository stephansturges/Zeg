# Zeg llama.cpp patch set

This directory is not a general-purpose llama.cpp distribution. The following
changes are intentional and are part of the pinned runtime contract.

## Static backend closure

- `ggml/src/ggml-backend-reg.cpp` registers CPU, Accelerate/BLAS, and Metal in
  a fixed table. Dynamic backend loading and discovery entry points are inert.
- Unused public backend headers and the dynamic-loader implementation are not
  vendored.
- `src/llama-model.cpp` constructs Qwen3 only. Other architecture factory
  cases are compile-time excluded, and only `src/models/qwen3.cpp` is present.
- Model saving and quantization implementations are not vendored. Session/model
  file-save entry points fail closed, gguf file writers are inert, and the
  shared file helper permits read-binary mode only. In-memory state APIs remain.
- `include/LlamaLocal.h` is a local umbrella header for the minimal C API.

## Sealed Metal runtime

- `ggml/src/ggml-metal/ggml-metal-device.m` opens exactly
  `Bundle.main.resourceURL/Metal/ggml-llama.metallib`, requires a regular file,
  and creates the library only from that URL.
- Runtime Metal source compilation, embedded-source fallback,
  executable-directory lookup, default-library lookup, and environment-selected
  paths are removed. `ggml_metal_library_init_from_source` is an inert ABI stub.
- Tensor/BF16 capabilities are derived from the Metal device family and the
  sealed metallib instead of compiling probe kernels at runtime.
- The shader library targets the bundled dense S1-mini graph. It retains
  128-channel attention and the floating-point, Q4_K and Q6_K products
  required by its weights. Unused attention sizes, quantized KV formats
  and expert matrix template instantiations have been removed. Revisit
  these choices before admitting a different GGUF or KV format.
- On the base M1, dense Q4_K and Q6_K products with 1024, 2048 or 3072
  input features and 9–128 rows use a single SIMD group per tile. The
  kernels unpack the original K blocks into half-precision matrix
  registers and accumulate in float. The lane mapping was checked on
  that GPU. Other devices retain upstream dispatch. Preparation caches
  the specialized pipelines from the sealed library. The vector path
  can verify up to eight proposed tokens per pass over the weights.
- On the same M1, the graph optimizer keeps compatible 128-channel RMS
  normalization, scaling and rotary encoding together. Short attention
  reduces its eight stripes inside one group. Partial masks stay bounded.
  The residual path writes the skip connection and the normalized values
  together. Compatible gate, up and SiLU operations share a launch.
- Paired activations use the producer's existing allocation only when all
  consumers in the encoder have compatible inputs and ready pipelines.
  The gate and attention projections use the even row of each pair. The
  down projection uses compact pairs. The large vocabulary projection
  can stage up to 96 KiB in graph-owned scratch after the logits, with a
  checked buffer span. Other layouts keep the standard float handoff.
- The pipeline cache uses a single lookup per request. No expanded weight
  cache, model conversion or runtime shader compilation is needed.
- For the final greedy S1-mini vocabulary projection on M1, a private
  operation parameter requests tile winners on shared memory. The Q6_K
  verifier unpacks four values in parallel and compares eight candidates
  per SIMD group for 2–8 rows. Larger batches compare 16 or 32 candidates.
  The short verifier can also cover 9–11 rows without matrix support.
  Score and ID pairs use the front of the existing row. Accelerate scans
  the reduced scores in vocabulary order. Reused graphs reset the request
  on every dispatch. Full logits, suppression, callbacks and unsupported
  configurations retain the normal layout.
- The local single-sequence greedy API synchronizes each output batch and
  uses Accelerate directly on completed CPU or shared Metal rows. Only the
  selected token IDs leave the graph. Private device storage and suppressed
  winners use one scratch row. The general llama.cpp API stays available.
- `zeg_weight_read_budget` samples the output projection and a page of
  each block's down projection with `mincore`. On a miss it budgets at
  most half the free pages, excluding speculative reads. The app hints
  reads of tensor data before Metal generation. The single-file loader
  borrows the same read-only GGUF stream that the session keeps open
  until after model teardown. No pages are pinned.

## Fixed production policy

All environment-variable steering was replaced by fixed or explicit API
policy in the patched ggml/llama sources. Debug/capture/trace switches are off;
supported fusion and graph optimizations are on; device selection is the
default Metal device; graph reuse follows explicit request parameters; and no
driver environment is mutated. The checker requires zero `getenv(` and no
`setenv(` in this closure.

## Offline and privacy hardening

- Android `dlopen`/`dlsym` and backtrace-loading code is removed.
- Runtime error/help strings containing remote URLs are replaced with local,
  content-free guidance.
- The vendored closure has no downloader, HTTP, DNS, socket, telemetry,
  updater, server, RPC, or durable user-text persistence component.

## Files patched from upstream

The byte manifest marks the following paths as `patched`:

- `ggml/src/ggml-backend-meta.cpp`
- `ggml/src/ggml-backend-reg.cpp`
- `ggml/src/ggml-backend.cpp`
- `ggml/src/ggml-cpu/ggml-cpu.c`
- `ggml/src/ggml-cpu/ggml-cpu.cpp`
- `ggml/src/ggml-cpu/arch/arm/quants.c` (trailing blank-line cleanup)
- `ggml/src/ggml-cpu/unary-ops.cpp` (trailing blank-line cleanup)
- `ggml/src/ggml-cpu/vec.h`
- `ggml/src/ggml-metal/ggml-metal-context.m`
- `ggml/src/ggml-metal/ggml-metal-device.m`
- `ggml/src/ggml-metal/ggml-metal-ops.cpp`
- `ggml/src/ggml-metal/ggml-metal-ops.h`
- `ggml/src/ggml-metal/ggml-metal.cpp`
- `ggml/src/ggml-metal/ggml-metal.metal.in` is the patched upstream
  `ggml-metal.metal` source. The build script copies it unchanged to the
  path recorded in `METALLIB.json` in a temporary directory. This keeps
  SwiftPM from compiling a second copy without the Metal include paths.
- `ggml/src/ggml.c`
- `ggml/src/ggml.cpp`
- `ggml/src/gguf.cpp`
- `src/llama-batch.cpp`
- `src/llama-context.cpp`
- `src/llama-context.h`
- `src/llama-graph.cpp`
- `src/llama-graph.h`
- `src/llama-grammar.cpp` (trailing blank-line cleanup)
- `src/llama-kv-cache-dsv4.cpp`
- `src/llama-kv-cache-iswa.cpp`
- `src/llama-kv-cache.cpp`
- `src/llama-model-loader.cpp`
- `src/llama-model.cpp`
- `src/llama-mmap.cpp`
- `src/llama.cpp`

The local-only file is `include/LlamaLocal.h`. All other manifest entries are
byte-identical excerpts of the pinned upstream commit.
