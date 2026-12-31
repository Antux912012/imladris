[CCode (cheader_filename = "imladris_mithril.h")]
namespace Imladris.Mithril {
    [CCode (cname = "mithril_free")]
    public void free (void* ptr);

    [CCode (cname = "mithril_utf8_byte_to_utf16_col")]
    public int32 utf8_byte_to_utf16_col (string line_utf8, int32 byte_offset);

    [CCode (cname = "mithril_utf16_col_to_utf8_byte")]
    public int32 utf16_col_to_utf8_byte (string line_utf8, int32 utf16_col);

    [CCode (cname = "mithril_compute_chunk_key")]
    public string? compute_chunk_key (
        string language,
        string normalized_code,
        string upstream_keys_joined,
        string env_closure_digest,
        string rng_seed
    );

    [CCode (cname = "mithril_ed25519_ensure_keypair")]
    public bool ed25519_ensure_keypair (
        string priv_pem_path,
        string pub_pem_path,
        out string? error_out = null
    );

    [CCode (cname = "mithril_compute_merkle_root")]
    public string? compute_merkle_root (
        string manuscript_sha256,
        string inputs_manifest_json,
        string env_manifest_json,
        string outputs_manifest_json,
        string ai_claims_json,
        string timestamp_utc
    );

    [CCode (cname = "mithril_ed25519_sign_hex")]
    public string? ed25519_sign_hex (
        string priv_pem_path,
        string merkle_root_hex,
        out string? error_out = null
    );

    [CCode (cname = "mithril_ed25519_verify_hex")]
    public bool ed25519_verify_hex (
        string pub_pem_path,
        string merkle_root_hex,
        string signature_b64,
        out string? error_out = null
    );

    [CCode (cname = "MithrilPolicyResult", copy_function = "mithril_policy_result_copy", destroy_function = "mithril_policy_result_clear", has_type_id = false)]
    public struct PolicyResult {
        public bool valid;
        public bool airgapped_locked;
        public bool phi_lock_locked;
        public bool allow_mcp_exec;
        public string? error_message;
    }

    [CCode (cname = "mithril_parse_enterprise_policy")]
    public void parse_enterprise_policy (string json_text, out PolicyResult out_result);

    [CCode (cname = "mithril_is_path_inside_root")]
    public bool is_path_inside_root (
        string workspace_root,
        string candidate_path,
        out string? resolved_out = null
    );
}
