// Recall: C interface to Anki's Rust backend. See rust/src/lib.rs.
#ifndef RECALL_BRIDGE_H
#define RECALL_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

typedef struct RecallBuffer {
    uint8_t *data;
    size_t len;
} RecallBuffer;

typedef struct RecallBackend RecallBackend;

RecallBackend *recall_backend_open(const uint8_t *init, size_t init_len, RecallBuffer *err_out);
void recall_backend_close(RecallBackend *backend);
int32_t recall_backend_command(const RecallBackend *backend, uint32_t service, uint32_t method,
                               const uint8_t *input, size_t input_len, RecallBuffer *output);
void recall_buffer_free(RecallBuffer buf);

#endif
