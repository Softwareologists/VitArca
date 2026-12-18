// Stub for ABIs where llama.cpp is not built; reports no support instead of failing to link.
#include "vitarca_llm.h"

#include <cstdio>
#include <cstring>

namespace {
void set_err(char *err, size_t err_len, const char *msg) {
    if (err && err_len > 0) std::snprintf(err, err_len, "%s", msg);
}
}  // namespace

extern "C" {

int vl_is_supported(void) { return 0; }

vl_model *vl_load(const char *, int32_t, int32_t, char *err, size_t err_len) {
    set_err(err, err_len, "unsupported ABI");
    return nullptr;
}

char *vl_generate(vl_model *, const char *, const char *, const char *, int32_t, float, vl_stats *,
                  char *err, size_t err_len) {
    set_err(err, err_len, "unsupported ABI");
    return nullptr;
}

void vl_cancel(vl_model *) {}

void vl_reset_cancel(vl_model *) {}

void vl_free_string(char *) {}

void vl_unload(vl_model *) {}

}
