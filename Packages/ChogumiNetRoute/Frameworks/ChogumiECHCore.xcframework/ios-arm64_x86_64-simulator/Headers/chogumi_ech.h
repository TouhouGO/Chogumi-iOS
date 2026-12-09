#ifndef CHOGUMI_ECH_H
#define CHOGUMI_ECH_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*ChogumiECHConfigCallback)(void *ctx, const char *ech_base64);

typedef struct {
    int32_t status_code;
    char *headers_json;     // JSON array of [name, value] string pairs; NULL on error
    uint8_t *body_ptr;      // Response body bytes; NULL if empty or error
    size_t body_len;
    int32_t error_code;     // 0=ok, 1=invalid_arg, 2=host_not_allowed, 3=cancelled, 4=timeout, 5=ech_failed, 6=network_error, 7=stopped
    char *error_message;    // UTF-8 error detail; NULL on success
} ChogumiECHResponse;

uint64_t chogumi_ech_create(
    const char *initial_ech_base64,
    void *callback_ctx,
    ChogumiECHConfigCallback on_ech_config
);

void chogumi_ech_roundtrip(
    uint64_t handle,
    uint64_t request_id,
    const char *method,
    const char *url,
    const char *headers_json,
    const uint8_t *body_ptr,
    size_t body_len,
    int64_t timeout_ms,
    ChogumiECHResponse *out_response
);

void chogumi_ech_cancel(uint64_t handle, uint64_t request_id);
void chogumi_ech_reset_network(uint64_t handle);
void chogumi_ech_destroy(uint64_t handle);
void chogumi_ech_free_response(ChogumiECHResponse *response);

#ifdef __cplusplus
}
#endif

#endif
