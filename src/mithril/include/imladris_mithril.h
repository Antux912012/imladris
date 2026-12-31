/* SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> */
/* SPDX-License-Identifier: Apache-2.0 */

#ifndef IMLADRIS_MITHRIL_H
#define IMLADRIS_MITHRIL_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

void mithril_free(void *ptr);

/* 1. UTF-8 <-> UTF-16 LSP Coordinate Conversion */
int32_t mithril_utf8_byte_to_utf16_col(const char *line_utf8, int32_t byte_offset);
int32_t mithril_utf16_col_to_utf8_byte(const char *line_utf8, int32_t utf16_col);

/* 2. Content-Addressed DAG Chunk Key (64-char lowercase SHA-256 hex, g_strdup) */
char *mithril_compute_chunk_key(
    const char *language,
    const char *normalized_code,
    const char *upstream_keys_joined,
    const char *env_closure_digest,
    const char *rng_seed
);

/* 3. Ed25519 Keypair & Merkle Provenance Receipt */
bool mithril_ed25519_ensure_keypair(
    const char *priv_pem_path,
    const char *pub_pem_path,
    char **error_out
);

/* Canonical SHA-256 over length-prefixed fields; includes timestamp_utc (maps to JSON timestampUtc) */
char *mithril_compute_merkle_root(
    const char *manuscript_sha256,
    const char *inputs_manifest_json,
    const char *env_manifest_json,
    const char *outputs_manifest_json,
    const char *ai_claims_json,
    const char *timestamp_utc
);

char *mithril_ed25519_sign_hex(
    const char *priv_pem_path,
    const char *merkle_root_hex,
    char **error_out
);

bool mithril_ed25519_verify_hex(
    const char *pub_pem_path,
    const char *merkle_root_hex,
    const char *signature_b64,
    char **error_out
);

/* 4. Fail-Closed Enterprise Policy Parser */
typedef struct {
    bool valid;
    bool airgapped_locked;
    bool phi_lock_locked;
    bool allow_mcp_exec;
    char *error_message;
} MithrilPolicyResult;

void mithril_parse_enterprise_policy(const char *json_text, MithrilPolicyResult *out_result);
void mithril_policy_result_copy(const MithrilPolicyResult *src, MithrilPolicyResult *dst);
void mithril_policy_result_clear(MithrilPolicyResult *res);

/* 5. Canonical Workspace Path Guard (realpath containment) */
bool mithril_is_path_inside_root(
    const char *workspace_root,
    const char *candidate_path,
    char **resolved_out
);

#ifdef __cplusplus
}
#endif
#endif /* IMLADRIS_MITHRIL_H */
