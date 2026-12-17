#pragma once

// Keep this umbrella C-only for the Swift importer.
#include "llama.h"
#include "ggml.h"
#include "ggml-alloc.h"
#include "ggml-backend.h"
#include "ggml-blas.h"
#include "ggml-cpu.h"
#include "ggml-metal.h"
#include "ggml-opt.h"
#include "gguf.h"

#ifdef __cplusplus
extern "C" {
#endif
// Synchronous, single-sequence greedy decoding. Each requested output
// produces one token ID in batch order. No logits outlive the call.
int32_t zeg_decode_greedy(struct llama_context * ctx, struct llama_batch batch,
                          llama_token * tokens, uint32_t count);
// Best-effort read-ahead budget in bytes. Zero for resident weights.
uint64_t zeg_weight_read_budget(const struct llama_model * model);
#ifdef __cplusplus
}
#endif
