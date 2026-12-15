// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Imladris.AI;
using Imladris.Core;
using Imladris.Services;

namespace Imladris.Tests {

    private static void test_harness_prompt_argv_variants () {
        string[] agy = ElrondHarnessManager.build_prompt_argv (HarnessKind.ANTIGRAVITY, "/usr/bin/agy", "hello");
        assert (agy.length == 4);
        assert (agy[0] == "/usr/bin/agy");
        assert (agy[1] == "-p");
        assert (agy[2] == "hello");
        assert (agy[3] == "--disable-slash-commands");

        string[] claude = ElrondHarnessManager.build_prompt_argv (HarnessKind.CLAUDE_CODE, "/usr/bin/claude", "analyze");
        assert (claude.length == 5);
        assert (claude[1] == "-p");
        assert (claude[3] == "--output-format");
        assert (claude[4] == "text");

        string[] codex = ElrondHarnessManager.build_prompt_argv (HarnessKind.CODEX, "/usr/bin/codex", "fix bug");
        assert (codex.length == 3);
        assert (codex[1] == "exec");
        assert (codex[2] == "fix bug");

        string[] opencode = ElrondHarnessManager.build_prompt_argv (HarnessKind.OPENCODE, "/usr/bin/opencode", "plan");
        assert (opencode.length == 3);
        assert (opencode[1] == "run");
    }

    private static void test_vps_probe_parsing_and_remote_exec () {
        var prof = new SshProfile ("vps-1", "GPU Box", "10.0.0.42", 2222, "researcher");
        string probe_out = """
claude|/home/researcher/.local/bin/claude
codex|/usr/local/bin/codex
unknown_tool|/usr/bin/unknown_tool
""";
        var found = ElrondHarnessManager.parse_vps_probe_output (probe_out, prof);
        assert (found.size == 2);
        assert (found[0].id == "vps:vps-1:claude");
        assert (found[0].location == HarnessLocation.REMOTE_VPS);
        assert (found[0].kind == HarnessKind.CLAUDE_CODE);
        assert (found[0].vps_label == "GPU Box");
        assert (found[1].id == "vps:vps-1:codex");

        string remote_cmd = ElrondHarnessManager.build_remote_exec_command (
            { "/usr/local/bin/codex", "exec", "check R's tests" },
            "/srv/work dir"
        );
        assert (remote_cmd.contains ("cd "));
        assert (remote_cmd.contains ("/srv/work dir"));
        assert (remote_cmd.contains ("codex"));

        string[] tunnel = ElrondHarnessManager.build_vps_tunnel_argv (prof, 18081, 8081);
        string joined = string.joinv (" ", tunnel);
        assert (joined.contains ("-L 127.0.0.1:18081:127.0.0.1:8081"));
        assert (joined.contains ("ExitOnForwardFailure=yes"));
        assert (joined.contains ("researcher@10.0.0.42"));
    }

    private static void test_elrond_optimizer_performance_flags () {
        var probe = new ElrondHardwareProbeResult ();
        probe.physical_cores = 8;
        probe.effective_tier = ElrondHardwareTier.TIER_1_NVIDIA_DGPU;
        var dev = new ElrondVulkanDevice (
            "Vulkan0",
            "NVIDIA RTX",
            16384,
            16384,
            ElrondHardwareTier.TIER_1_NVIDIA_DGPU,
            false
        );
        probe.selected_device = dev;

        string[] argv = ElrondOptimizer.build_optimized_argv (
            "/usr/local/bin/llama-server",
            "/models/qwen.gguf",
            null,
            probe,
            true,
            ElrondComputeMode.AUTO,
            false,
            8081
        );
        string joined = string.joinv (" ", argv);
        assert (joined.contains ("--cont-batching"));
        assert (joined.contains ("--cache-reuse 256"));
        assert (joined.contains ("--no-webui"));
        assert (joined.contains ("-t 4"));
        assert (joined.contains ("-tb 8"));
        assert (joined.contains ("--flash-attn on"));
    }

    public static int main (string[] args) {
        Test.init (ref args);
        Test.add_func ("/elrond_harness/prompt_argv_variants", test_harness_prompt_argv_variants);
        Test.add_func ("/elrond_harness/vps_probe_parsing_and_remote_exec", test_vps_probe_parsing_and_remote_exec);
        Test.add_func ("/elrond_harness/optimizer_performance_flags", test_elrond_optimizer_performance_flags);
        return Test.run ();
    }
}
