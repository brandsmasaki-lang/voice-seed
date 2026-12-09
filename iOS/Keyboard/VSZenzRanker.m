#import "VSZenzRanker.h"
#include <llama/llama.h>
#include <math.h>

static void noLog(enum ggml_log_level level, const char *text, void *data) {}

@implementation VSZenzRanker {
    struct llama_model *_model;
    struct llama_context *_context;
}

- (nullable instancetype)initWithModelPath:(NSString *)path {
    if (!(self = [super init])) return nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        llama_log_set(noLog, NULL);
        llama_backend_init();
    });
    struct llama_model_params params = llama_model_default_params();
    static ggml_backend_dev_t devices[] = {NULL};
    params.devices = devices;
    params.n_gpu_layers = 0;
    params.use_mmap = true;
    _model = llama_model_load_from_file(path.fileSystemRepresentation, params);
    if (!_model) return nil;
    struct llama_context_params ctx = llama_context_default_params();
    ctx.n_ctx = 128;
    ctx.n_batch = 64;
    ctx.n_ubatch = 32;
    ctx.n_threads = 2;
    ctx.n_threads_batch = 2;
    ctx.offload_kqv = false;
    _context = llama_init_from_model(_model, ctx);
    if (!_context) return nil;
    return self;
}

- (void)dealloc {
    if (_context) llama_free(_context);
    if (_model) llama_model_free(_model);
}

// Only compare tokens from complete dictionary matches. Decode a shared
// prefix once, and stop at the first character that identifies a single
// candidate. Ambiguous, out-of-vocabulary or weak evidence leaves the IME alone.
- (nullable NSString *)preferredForPrompt:(NSString *)prompt candidates:(NSArray<NSString *> *)candidates {
    const int count = (int)candidates.count;
    if (count < 2 || count > 8 || prompt.length > 128) return nil;
    const struct llama_vocab *vocab = llama_model_get_vocab(_model);
    llama_token tokens[64], choices[8][16];
    int lengths[8];
    int n = llama_tokenize(vocab, prompt.UTF8String, (int)strlen(prompt.UTF8String), tokens, 64, true, false);
    if (n < 1 || n > 64) return nil;
    for (int i = 0; i < count; ++i) {
        const char *word = candidates[i].UTF8String;
        lengths[i] = llama_tokenize(vocab, word, (int)strlen(word), choices[i], 16, false, false);
        if (lengths[i] < 1 || lengths[i] > 16) return nil;
    }
    llama_kv_cache_clear(_context);
    NSString *winner = nil;
    for (int pos = 0; pos < 8; ++pos) {
        if (llama_decode(_context, llama_batch_get_one(tokens, n)) != 0) break;
        const float *scores = llama_get_logits_ith(_context, -1);
        if (!scores) break;
        int best = -1;
        float max = -INFINITY, runner = -INFINITY;
        for (int i = 0; i < count; ++i) {
            if (lengths[i] < 0) continue;
            if (pos >= lengths[i]) goto finish;
            int token = choices[i][pos];
            if (token < 0 || token >= llama_vocab_n_tokens(vocab)) goto finish;
            if (token == best) continue;
            if (scores[token] > max) {
                runner = max;
                max = scores[token];
                best = token;
            } else if (scores[token] > runner) runner = scores[token];
        }
        if (best < 0 || max - runner < 0.5f) break;
        for (int j = 0; j < llama_vocab_n_tokens(vocab); ++j) {
            if (scores[j] > max + 1.0f) goto finish;
        }
        int remaining = 0, index = -1;
        for (int i = 0; i < count; ++i) {
            if (lengths[i] > pos && choices[i][pos] == best) { ++remaining; index = i; }
            else lengths[i] = -1;
        }
        if (remaining == 1) { winner = candidates[index]; break; }
        tokens[0] = best;
        n = 1;
    }
finish:
    llama_kv_cache_clear(_context);
    return winner;
}
@end
