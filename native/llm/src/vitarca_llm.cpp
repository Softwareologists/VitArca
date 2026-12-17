// C API over llama.cpp for on-device extraction. Never logs prompt or output text.
#include "vitarca_llm.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#include "llama.h"
#include "json-schema-to-grammar.h"
#include <nlohmann/json.hpp>

struct vl_model {
    llama_model *model = nullptr;
    llama_context *ctx = nullptr;
    int32_t n_ctx = 0;
};

namespace {

void set_err(char *err, size_t err_len, const std::string &msg) {
    if (err && err_len > 0) std::snprintf(err, err_len, "%s", msg.c_str());
}

void quiet_log(ggml_log_level level, const char *text, void *) {
    if (level >= GGML_LOG_LEVEL_WARN && level != GGML_LOG_LEVEL_CONT) std::fputs(text, stderr);
}

void init_backend_once() {
    static std::once_flag once;
    std::call_once(once, [] {
        llama_log_set(quiet_log, nullptr);
        llama_backend_init();
    });
}

/* Uses the model's own template; ChatML when it has none or llama.cpp cannot apply it. */
std::string build_prompt(const llama_model *model, const char *system_prompt, const char *user_prompt) {
    std::vector<llama_chat_message> msgs;
    if (system_prompt && *system_prompt) msgs.push_back({"system", system_prompt});
    msgs.push_back({"user", user_prompt});

    const char *tmpl = llama_model_chat_template(model, nullptr);
    if (tmpl) {
        size_t chars = 0;
        for (const auto &m : msgs) chars += std::strlen(m.content);
        std::vector<char> buf(chars * 2 + 1024);
        int32_t n = llama_chat_apply_template(tmpl, msgs.data(), msgs.size(), true, buf.data(), buf.size());
        if (n > static_cast<int32_t>(buf.size())) {
            buf.resize(n);
            n = llama_chat_apply_template(tmpl, msgs.data(), msgs.size(), true, buf.data(), buf.size());
        }
        if (n > 0) return std::string(buf.data(), n);
    }

    std::string out;
    for (const auto &m : msgs) out += std::string("<|im_start|>") + m.role + "\n" + m.content + "<|im_end|>\n";
    out += "<|im_start|>assistant\n";
    return out;
}

}  // namespace

extern "C" {

int vl_is_supported(void) { return 1; }

vl_model *vl_load(const char *path, int32_t n_ctx, int32_t n_threads, char *err, size_t err_len) {
    if (!path || n_ctx <= 0) {
        set_err(err, err_len, "invalid arguments");
        return nullptr;
    }
    init_backend_once();

    llama_model_params mp = llama_model_default_params();
    mp.n_gpu_layers = 0;
    llama_model *model = llama_model_load_from_file(path, mp);
    if (!model) {
        set_err(err, err_len, "failed to load model file");
        return nullptr;
    }

    llama_context_params cp = llama_context_default_params();
    cp.n_ctx = static_cast<uint32_t>(n_ctx);
    cp.n_batch = std::min<uint32_t>(cp.n_ctx, 512);
    cp.n_threads = n_threads > 0 ? n_threads : 1;
    cp.n_threads_batch = cp.n_threads;
    llama_context *ctx = llama_init_from_model(model, cp);
    if (!ctx) {
        llama_model_free(model);
        set_err(err, err_len, "failed to create context");
        return nullptr;
    }

    auto *handle = new (std::nothrow) vl_model();
    if (!handle) {
        llama_free(ctx);
        llama_model_free(model);
        set_err(err, err_len, "out of memory");
        return nullptr;
    }
    handle->model = model;
    handle->ctx = ctx;
    handle->n_ctx = n_ctx;
    return handle;
}

char *vl_generate(vl_model *m, const char *system_prompt, const char *user_prompt,
                  const char *json_schema, int32_t max_tokens, float temperature,
                  vl_stats *stats, char *err, size_t err_len) {
    if (!m || !user_prompt || max_tokens <= 0) {
        set_err(err, err_len, "invalid arguments");
        return nullptr;
    }
    const auto started = std::chrono::steady_clock::now();
    if (stats) *stats = {0, 0, 0};

    const llama_vocab *vocab = llama_model_get_vocab(m->model);
    llama_memory_clear(llama_get_memory(m->ctx), true);

    const std::string prompt = build_prompt(m->model, system_prompt, user_prompt);
    int32_t n_prompt = -llama_tokenize(vocab, prompt.c_str(), prompt.size(), nullptr, 0, true, true);
    if (n_prompt <= 0) {
        set_err(err, err_len, "tokenization failed");
        return nullptr;
    }
    std::vector<llama_token> tokens(n_prompt);
    if (llama_tokenize(vocab, prompt.c_str(), prompt.size(), tokens.data(), tokens.size(), true, true) < 0) {
        set_err(err, err_len, "tokenization failed");
        return nullptr;
    }
    constexpr int32_t kMinOutputTokens = 16;
    if (m->n_ctx - n_prompt < kMinOutputTokens) {
        set_err(err, err_len, "prompt exceeds context");
        return nullptr;
    }
    max_tokens = std::min(max_tokens, m->n_ctx - n_prompt);

    llama_sampler *chain = llama_sampler_chain_init(llama_sampler_chain_default_params());
    if (json_schema) {
        std::string grammar;
        try {
            grammar = json_schema_to_grammar(nlohmann::ordered_json::parse(json_schema));
        } catch (const std::exception &) {
            llama_sampler_free(chain);
            set_err(err, err_len, "invalid JSON schema");
            return nullptr;
        }
        llama_sampler *g = llama_sampler_init_grammar(vocab, grammar.c_str(), "root");
        if (!g) {
            llama_sampler_free(chain);
            set_err(err, err_len, "grammar rejected");
            return nullptr;
        }
        llama_sampler_chain_add(chain, g);
    }
    if (temperature <= 0.0f) {
        llama_sampler_chain_add(chain, llama_sampler_init_greedy());
    } else {
        llama_sampler_chain_add(chain, llama_sampler_init_temp(temperature));
        llama_sampler_chain_add(chain, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
    }

    std::string output;
    int32_t produced = 0;
    const int32_t n_batch = static_cast<int32_t>(llama_n_batch(m->ctx));
    bool ok = true;
    for (int32_t off = 0; off < n_prompt && ok; off += n_batch) {
        const int32_t n = std::min(n_batch, n_prompt - off);
        if (llama_decode(m->ctx, llama_batch_get_one(tokens.data() + off, n)) != 0) {
            set_err(err, err_len, "prompt decode failed");
            ok = false;
        }
    }

    while (ok && produced < max_tokens) {
        llama_token tok = llama_sampler_sample(chain, m->ctx, -1);
        if (llama_vocab_is_eog(vocab, tok)) break;
        char piece[256];
        int32_t n = llama_token_to_piece(vocab, tok, piece, sizeof piece, 0, false);
        if (n < 0) {
            set_err(err, err_len, "detokenization failed");
            ok = false;
            break;
        }
        output.append(piece, n);
        ++produced;
        if (produced >= max_tokens) break;
        if (llama_decode(m->ctx, llama_batch_get_one(&tok, 1)) != 0) {
            set_err(err, err_len, "decode failed");
            ok = false;
        }
    }
    llama_sampler_free(chain);
    if (!ok) return nullptr;

    char *result = static_cast<char *>(std::malloc(output.size() + 1));
    if (!result) {
        set_err(err, err_len, "out of memory");
        return nullptr;
    }
    std::memcpy(result, output.c_str(), output.size() + 1);
    if (stats) {
        stats->prompt_tokens = n_prompt;
        stats->output_tokens = produced;
        stats->duration_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                                 std::chrono::steady_clock::now() - started).count();
    }
    return result;
}

void vl_free_string(char *s) { std::free(s); }

void vl_unload(vl_model *m) {
    if (!m) return;
    llama_free(m->ctx);
    llama_model_free(m->model);
    delete m;
}

}
