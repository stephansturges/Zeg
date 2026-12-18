#pragma once
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

struct llama_model;
struct zeg_smart_context;
typedef void (*zeg_emit)(const char *bytes, size_t count);

// The caller owns model and must release the decoder before freeing it.
struct zeg_smart_context *zeg_smart_create(struct llama_model *model, const char *path,
                                           const char *prefix, const char *suffix);
void zeg_smart_free(struct zeg_smart_context *decoder);
int zeg_smart_decode(struct zeg_smart_context *decoder, const char *text, size_t length,
                     size_t limit, zeg_emit emit);

#ifdef __cplusplus
}
#endif
