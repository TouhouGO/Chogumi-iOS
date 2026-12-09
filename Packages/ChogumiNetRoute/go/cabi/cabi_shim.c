#include <stdlib.h>
#include <string.h>
#include "chogumi_ech.h"

extern uint64_t chogumi_ech_go_create(
    char *initial_ech_base64,
    void *callback_ctx,
    ChogumiECHConfigCallback on_ech_config
);

extern void chogumi_ech_go_roundtrip(
    uint64_t handle,
    uint64_t request_id,
    char *method,
    char *url,
    char *headers_json,
    uint8_t *body_ptr,
    size_t body_len,
    int64_t timeout_ms,
    ChogumiECHResponse *out_response
);

extern void chogumi_ech_go_cancel(uint64_t handle, uint64_t request_id);
extern void chogumi_ech_go_reset_network(uint64_t handle);
extern void chogumi_ech_go_destroy(uint64_t handle);

void chogumi_ech_invoke_config_callback(
    ChogumiECHConfigCallback cb,
    void *ctx,
    const char *ech_base64
) {
    if (cb != NULL) {
        cb(ctx, ech_base64);
    }
}

uint64_t chogumi_ech_create(
    const char *initial_ech_base64,
    void *callback_ctx,
    ChogumiECHConfigCallback on_ech_config
) {
    return chogumi_ech_go_create((char *)initial_ech_base64, callback_ctx, on_ech_config);
}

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
) {
    if (out_response == NULL) {
        return;
    }
    memset(out_response, 0, sizeof(*out_response));
    chogumi_ech_go_roundtrip(
        handle,
        request_id,
        (char *)method,
        (char *)url,
        (char *)headers_json,
        (uint8_t *)body_ptr,
        body_len,
        timeout_ms,
        out_response
    );
}

void chogumi_ech_cancel(uint64_t handle, uint64_t request_id) {
    chogumi_ech_go_cancel(handle, request_id);
}

void chogumi_ech_reset_network(uint64_t handle) {
    chogumi_ech_go_reset_network(handle);
}

void chogumi_ech_destroy(uint64_t handle) {
    chogumi_ech_go_destroy(handle);
}

void chogumi_ech_free_response(ChogumiECHResponse *response) {
    if (response == NULL) {
        return;
    }
    if (response->headers_json != NULL) {
        free(response->headers_json);
        response->headers_json = NULL;
    }
    if (response->body_ptr != NULL) {
        free(response->body_ptr);
        response->body_ptr = NULL;
    }
    if (response->error_message != NULL) {
        free(response->error_message);
        response->error_message = NULL;
    }
    response->body_len = 0;
    response->status_code = 0;
    response->error_code = 0;
}
