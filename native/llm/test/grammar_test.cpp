// Loads a real GGUF and checks that schema-constrained generation closes valid JSON.
#include "vitarca_llm.h"

#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <sstream>
#include <string>

#include <nlohmann/json.hpp>

namespace {

std::string read_file(const char *path) {
    std::ifstream in(path, std::ios::binary);
    std::stringstream ss;
    ss << in.rdbuf();
    return ss.str();
}

int fail(const char *msg, const char *detail = "") {
    std::fprintf(stderr, "FAIL: %s %s\n", msg, detail);
    return 1;
}

}  // namespace

int main(int argc, char **argv) {
    if (argc != 4) return fail("usage: grammar_test <model.gguf> <schema.json> <lab_page.txt>");
    const std::string schema = read_file(argv[2]);
    const std::string page = read_file(argv[3]);
    if (schema.empty() || page.empty()) return fail("fixture missing");
    if (!vl_is_supported()) return fail("vl_is_supported returned 0");

    char err[512] = {0};
    vl_model *model = vl_load(argv[1], 4096, 4, err, sizeof err);
    if (!model) return fail("vl_load", err);

    const char *system_prompt = "You are a medical lab report parser. Extract every observation. Respond strictly with single-line compact JSON with no indentation or markdown.";
    vl_stats stats = {0, 0, 0};
    char *out = vl_generate(model, system_prompt, page.c_str(), schema.c_str(), 2048, 0.0f, &stats, err, sizeof err);
    if (!out) {
        vl_unload(model);
        return fail("vl_generate", err);
    }
    const std::string json_text = out;
    vl_free_string(out);

    std::printf("prompt_tokens=%d output_tokens=%d duration_ms=%lld\n", stats.prompt_tokens, stats.output_tokens,
                static_cast<long long>(stats.duration_ms));
    std::printf("output[0..200]=%s\n", json_text.substr(0, 200).c_str());
    std::printf("output tail=%s\n", json_text.substr(json_text.size() > 300 ? json_text.size() - 300 : 0).c_str());

    int rc = 0;
    nlohmann::json parsed = nlohmann::json::parse(json_text, nullptr, false);
    if (parsed.is_discarded()) rc = fail("output is not valid JSON");
    else if (!parsed.is_object() || !parsed.contains("observations") || !parsed["observations"].is_array())
        rc = fail("no observations array");
    else if (stats.output_tokens <= 0) rc = fail("output_tokens not positive");

    char *plain = vl_generate(model, nullptr, "Say hi.", nullptr, 16, 0.0f, &stats, err, sizeof err);
    if (!plain) rc = fail("plain-text vl_generate", err);
    else vl_free_string(plain);

    vl_unload(model);
    if (rc == 0) std::printf("PASS\n");
    return rc;
}
