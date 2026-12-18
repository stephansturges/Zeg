// Smart and Quick use the same S1-mini by Superwhisper model on one serial
// worker. Only this context has the LoRA attached. Only its instruction stays
// in the usable KV cache after a request.
#include "ZegSmartDecode.h"
#include "LlamaLocal.h"
#include <algorithm>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

using Token = llama_token;
using Tokens = std::vector<Token>;
constexpr size_t MaxProposed = 41;

struct zeg_smart_context {
    const llama_vocab *vocab;
    std::unique_ptr<llama_adapter_lora, decltype(&llama_adapter_lora_free)> adapter{nullptr, llama_adapter_lora_free};
    std::unique_ptr<llama_context, decltype(&llama_free)> context{nullptr, llama_free};
    Tokens prefix, suffix;
};

namespace {
bool tokenize(const llama_vocab *v, const std::string &text, bool control, Tokens &out) {
    auto offset = out.size();
    out.resize(offset + text.size() + 64);
    int n = llama_tokenize(v, text.data(), int(text.size()), out.data()+offset, int(text.size()+64), false, control);
    if (n <= 0) return false;
    out.resize(offset+n);
    return true;
}
// Find a continuation using an exact suffix anchor. Prefer a position near
// the last verified span when words are repeated. No extra inference model.
size_t continuation(const Tokens &src, const Tokens &out, size_t cursor) {
    if (out.empty()) return 0;
    auto size = src.size();
    const auto len = std::min<size_t>({5, size, out.size()});
    for (size_t n=len; n; --n) {
        size_t best=size, distance=size+1;
        for (size_t end=n; end<size; ++end) {
            if (src[end-1] != out.back()) continue;
            if (!std::equal(out.end()-n, out.end(), src.begin()+end-n)) continue;
            size_t d=end>=cursor ? end-cursor : cursor-end+6;
            if (d<distance) { best=end; distance=d; }
        }
        // A single punctuation mark is ambiguous far away from our cursor.
        if (best<size && (n>1 || distance<=8 || out.size()==1)) return best;
    }
    return size;
}

int generate(zeg_smart_context &d, const Tokens &source, size_t limit, zeg_emit emit) {
    auto *ctx=d.context.get();
    auto *v=d.vocab;
    auto memory=llama_get_memory(ctx);
    const auto maxBatch=llama_n_batch(ctx);
    // Keep absolute positions in the combined token vector, but never
    // evaluate the fixed header a second time.
    Tokens prompt=d.prefix;
    prompt.insert(prompt.end(),source.begin(),source.end());
    prompt.insert(prompt.end(),d.suffix.begin(),d.suffix.end());
    if (prompt.size()+limit >= llama_n_ctx(ctx) || maxBatch < 2*MaxProposed) return 7;
    size_t shifted=d.prefix.size();
    while (prompt.size()-shifted > maxBatch-MaxProposed) {
        int n=int(std::min<size_t>(maxBatch,prompt.size()-shifted-1));
        if (llama_decode(ctx,llama_batch_get_one(prompt.data()+shifted,n))) return 5;
        shifted+=n;
    }
    Tokens accepted, block;
    accepted.reserve(limit);
    block.reserve(maxBatch);
    std::vector<int8_t> flags(maxBatch);
    Token predictions[MaxProposed+1];
    size_t cursor=0;
    size_t budget=MaxProposed;
    while (accepted.size() <= limit) {
        block.clear();
        // One already committed input plus zero or more guesses. A greedy
        // winner predicts each guess and one bonus token if they all match.
        if (accepted.empty()) block.assign(prompt.begin()+shifted,prompt.end());
        else block.push_back(accepted.back());
        size_t at=budget ? continuation(source,accepted,cursor) : source.size();
        size_t n=std::min({budget,source.size()-at,limit-accepted.size()});
        std::fill_n(flags.begin(),block.size()-1,0);
        std::fill_n(flags.begin()+block.size()-1,n+1,1);
        block.insert(block.end(),source.begin()+at,source.begin()+at+n);
        auto batch=llama_batch_get_one(block.data(),int(block.size()));
        batch.logits=flags.data();
        if (zeg_decode_greedy(ctx,batch,predictions,uint32_t(n+1))) return 5;
        for (size_t j=0; j<=n; ++j) {
            Token next=predictions[j];
            if (llama_vocab_is_eog(v,next)) {
                if (accepted.empty()) return 6;
                return 0;
            }
            if (accepted.size()==limit) return 6;
            char piece[4096];
            int len=llama_token_to_piece(v,next,piece,sizeof(piece),0,true);
            if (len<0) return 6;
            if (emit) emit(piece, size_t(len));
            accepted.push_back(next);
            if (j<n && next==source[at+j]) { continue; }
            if (j<n) {
                // Invalidate all unverified states. The verified token at
                // the mismatch is the input of the next model call.
                auto pos = llama_pos(prompt.size()+accepted.size()-1);
                if (!llama_memory_seq_rm(memory,0,pos,-1)) return 5;
            }
            if (j) cursor=at+j;
            budget = j>=2 ? 15 : 7;
            break;
        }
    }
    return 6;
}

} // namespace

extern "C" zeg_smart_context *zeg_smart_create(llama_model *base, const char *path,
                                                const char *prefix, const char *suffix) {
    try {
        auto d=std::make_unique<zeg_smart_context>();
        d->vocab=llama_model_get_vocab(base);
        d->adapter.reset(llama_adapter_lora_init(base,path));
        if (!d->adapter || !tokenize(d->vocab,prefix,true,d->prefix) ||
            !tokenize(d->vocab,suffix,true,d->suffix)) return nullptr;
        auto cp=llama_context_default_params();
        cp.n_ctx=4096;
        cp.n_batch=512;
        cp.n_ubatch=128;
        cp.n_threads=cp.n_threads_batch=4;
        cp.n_outputs_max=MaxProposed+1;
        cp.no_perf=true;
        d->context.reset(llama_init_from_model(base,cp));
        auto *ctx=d->context.get();
        auto *active=d->adapter.get();
        float scale=1.f;
        if (!ctx || llama_set_adapters_lora(ctx,&active,1,&scale)) return nullptr;
        if (llama_decode(ctx,llama_batch_get_one(d->prefix.data(),int(d->prefix.size())))) return nullptr;
        llama_synchronize(ctx);
        return d.release();
    } catch (...) { return nullptr; }
}

extern "C" int zeg_smart_decode(zeg_smart_context *d, const char *text, size_t length,
                                 size_t limit, zeg_emit emit) {
    if (!d || !text || !length || length>16000 || !limit || limit>672) return 7;
    int result=5;
    try {
        Tokens source;
        if (tokenize(d->vocab,std::string(text,length),false,source))
            result=generate(*d,source,limit,emit);
    } catch (...) { result=5; }
    // Remove all dictated words, generated text and unverified proposals
    // even on errors. A failed reset invalidates the entire context.
    if (!llama_memory_seq_rm(llama_get_memory(d->context.get()),0,llama_pos(d->prefix.size()),-1)) return 5;
    return result;
}

extern "C" void zeg_smart_free(zeg_smart_context *d) { delete d; }
