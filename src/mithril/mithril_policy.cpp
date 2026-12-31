// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

#include "imladris_mithril.h"

#include <glib.h>
#include <json-glib/json-glib.h>

#include <cstdlib>
#include <cstring>
#include <string>

namespace {

MithrilPolicyResult fail_closed(const std::string &reason) {
    MithrilPolicyResult res{};
    res.valid = false;
    res.airgapped_locked = true;
    res.phi_lock_locked = true;
    res.allow_mcp_exec = false;
    res.error_message = g_strdup(reason.c_str());
    return res;
}

bool read_optional_bool(JsonObject *obj, const char *key, bool &out_val, std::string &err) {
    if (!json_object_has_member(obj, key)) {
        out_val = false;
        return true;
    }
    JsonNode *node = json_object_get_member(obj, key);
    if (node == nullptr || !JSON_NODE_HOLDS_VALUE(node) || json_node_get_value_type(node) != G_TYPE_BOOLEAN) {
        err = std::string("Policy key '") + key + "' must be a boolean.";
        return false;
    }
    out_val = json_node_get_boolean(node);
    return true;
}

} // namespace

extern "C" {

void mithril_parse_enterprise_policy(const char *json_text, MithrilPolicyResult *out_result) {
    if (out_result == nullptr) {
        return;
    }
    try {
        if (json_text == nullptr || json_text[0] == '\0') {
            *out_result = fail_closed("Enterprise policy JSON is empty.");
            return;
        }

        JsonParser *parser = json_parser_new();
        GError *gerr = nullptr;
        if (!json_parser_load_from_data(parser, json_text, -1, &gerr)) {
            const std::string msg = gerr && gerr->message ? gerr->message : "Malformed JSON.";
            if (gerr) g_error_free(gerr);
            g_object_unref(parser);
            *out_result = fail_closed(std::string("Invalid enterprise policy JSON: ") + msg);
            return;
        }

        JsonNode *root = json_parser_get_root(parser);
        if (root == nullptr || !JSON_NODE_HOLDS_OBJECT(root)) {
            g_object_unref(parser);
            *out_result = fail_closed("Enterprise policy root must be a JSON object.");
            return;
        }

        JsonObject *obj = json_node_get_object(root);
        bool airgapped = false;
        bool phi_lock = false;
        bool allow_mcp_exec = false;
        std::string err;

        if (!read_optional_bool(obj, "airgapped_mode", airgapped, err) ||
            !read_optional_bool(obj, "phi_data_lock", phi_lock, err) ||
            !read_optional_bool(obj, "allow_mcp_exec", allow_mcp_exec, err)) {
            g_object_unref(parser);
            *out_result = fail_closed(err);
            return;
        }

        g_object_unref(parser);

        MithrilPolicyResult res{};
        res.valid = true;
        res.airgapped_locked = airgapped;
        res.phi_lock_locked = phi_lock;
        res.allow_mcp_exec = allow_mcp_exec;
        res.error_message = nullptr;
        *out_result = res;
    } catch (...) {
        *out_result = fail_closed("Unexpected C++ exception while parsing enterprise policy.");
    }
}

void mithril_policy_result_copy(const MithrilPolicyResult *src, MithrilPolicyResult *dst) {
    if (dst == nullptr) {
        return;
    }
    if (src == nullptr) {
        dst->valid = false;
        dst->airgapped_locked = true;
        dst->phi_lock_locked = true;
        dst->allow_mcp_exec = false;
        dst->error_message = nullptr;
        return;
    }
    dst->valid = src->valid;
    dst->airgapped_locked = src->airgapped_locked;
    dst->phi_lock_locked = src->phi_lock_locked;
    dst->allow_mcp_exec = src->allow_mcp_exec;
    dst->error_message = src->error_message ? g_strdup(src->error_message) : nullptr;
}

void mithril_policy_result_clear(MithrilPolicyResult *res) {
    if (res == nullptr) {
        return;
    }
    g_clear_pointer(&res->error_message, g_free);
    res->valid = false;
    res->airgapped_locked = true;
    res->phi_lock_locked = true;
    res->allow_mcp_exec = false;
}

bool mithril_is_path_inside_root(
    const char *workspace_root,
    const char *candidate_path,
    char **resolved_out
) {
    try {
        if (resolved_out != nullptr) {
            g_clear_pointer(resolved_out, g_free);
        }
        if (workspace_root == nullptr || candidate_path == nullptr ||
            workspace_root[0] == '\0' || candidate_path[0] == '\0') {
            return false;
        }

        char *root_real = realpath(workspace_root, nullptr);
        if (root_real == nullptr) {
            return false;
        }
        char *cand_real = realpath(candidate_path, nullptr);
        if (cand_real == nullptr) {
            std::free(root_real);
            return false;
        }

        const std::string root_str(root_real);
        const std::string cand_str(cand_real);
        std::free(root_real);
        std::free(cand_real);

        bool inside = (cand_str == root_str);
        if (!inside) {
            const std::string prefix = (root_str.back() == '/') ? root_str : (root_str + "/");
            inside = (cand_str.compare(0, prefix.size(), prefix) == 0);
        }

        if (inside && resolved_out != nullptr) {
            *resolved_out = g_strdup(cand_str.c_str());
        }
        return inside;
    } catch (...) {
        return false;
    }
}

} // extern "C"
