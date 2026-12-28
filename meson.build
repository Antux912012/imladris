# SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
# SPDX-License-Identifier: Apache-2.0

project('imladris', 'vala', 'c',
  version: '0.50.1',
  license: 'Apache-2.0',
  default_options: ['warning_level=1']
)

gnome = import('gnome')
cc = meson.get_compiler('c')
# Ensure universal x86-64 baseline compatibility (Intel 4th Gen Haswell through modern CPUs)
if host_machine.cpu_family() == 'x86_64' and get_option('buildtype') == 'release'
  add_project_arguments(cc.get_supported_arguments(['-mtune=generic']), language: 'c')
endif
m_dep = cc.find_library('m', required: false)
core_inc = include_directories('src/core')

deps = [
  dependency('gtk4', version: '>= 4.18'),
  dependency('libadwaita-1', version: '>= 1.8'),
  dependency('gtksourceview-5', version: '>= 5.10'),
  dependency('webkitgtk-6.0'),
  dependency('javascriptcoregtk-6.0'),
  dependency('libsoup-3.0'),
  dependency('json-glib-1.0'),
  dependency('libsecret-1', version: '>= 0.20'),
  dependency('gee-0.8'),
  dependency('gio-2.0', version: '>= 2.76'),
  dependency('gio-unix-2.0', version: '>= 2.76'),
  dependency('glib-2.0', version: '>= 2.76'),
  dependency('cairo'),
  dependency('pangocairo'),
  dependency('zlib'),
  dependency('sqlite3'),
  m_dep,
]

resources = gnome.compile_resources(
  'imladris-resources',
  'data/imladris.gresource.xml',
  source_dir: 'data',
  c_name: 'imladris'
)

sources = files(
  'src/main.vala',
  'src/Application.vala',
  'src/RibbonFactory.vala',
  'src/PopoverFactory.vala',
  'src/SmartRibbonHelpers.vala',
  'src/DocumentPage.vala',
  'src/ExecutionEngine.vala',
  'src/runners/LatexBuildRunner.vala',
  'src/runners/TypeScriptRunner.vala',
  'src/runners/LeanRunner.vala',
  'src/AiClient.vala',
  'src/ai/ElrondEngineController.vala',
  'src/ai/ElrondAgentLoop.vala',
  'src/ai/SulimoEngineBridge.vala',
  'src/ai/HarnessAndServerDetector.vala',
  'src/ai/ElrondHardwareProbe.vala',
  'src/ai/ElrondOptimizer.vala',
  'src/ai/LocalModelManager.vala',
  'src/ai/LocalEngineInstaller.vala',
  'src/ai/AiCompletionProvider.vala',
  'src/ai/CopilotAuthService.vala',
  'src/McpServer.vala',
  'src/AssistantPanel.vala',
  'src/Window.vala',
  'src/editor/AiBufferEditHelper.vala',
  'src/editor/CodeIntelliSenseEngine.vala',
  'src/editor/CodeIntelliSenseProvider.vala',
  'src/core/frontmatter_parser.vala',
  'src/core/notebook_serializer.vala',
  'src/core/project_scaffolder.vala',
  'src/core/FormatProfile.vala',
  'src/core/NativeCore.vala',
  'src/core/MallornManager.vala',
  'src/core/ChunkParser.vala',
  'src/core/MathChemEngine.vala',
  'src/core/LeanGeometryEngine.vala',
  'src/core/MermaidFlowEngine.vala',
  'src/core/QuartoExportEngine.vala',
  'src/core/RtfCodec.vala',
  'src/adapters/DocumentAdapter.vala',
  'src/services/RecoveryService.vala',
  'src/services/WorkspaceStateManager.vala',
  'src/services/SandboxController.vala',
  'src/services/PersistentSessionManager.vala',
  'src/services/HistoryManager.vala',
  'src/services/ZoteroService.vala',
  'src/services/DoiBibService.vala',
  'src/services/DatabaseService.vala',
  'src/services/ShinyService.vala',
  'src/editor/CitationCompletionProvider.vala',
  'src/editor/SqlCompletionProvider.vala',
  'src/services/ExportService.vala',
  'src/core/export_native.c',
  'src/services/MediaHelper.vala',
  'src/services/PackageIndexCache.vala',
  'src/plugins/PluginManager.vala',
  'src/bridges/galaxy_models.vala',
  'src/bridges/galaxy_client.vala',
  'src/bridges/galaxy_chunk_generator.vala',
  'src/bridges/WebSyncModels.vala',
  'src/bridges/WebSyncClient.vala',
  'src/services/WebSyncService.vala',
  'src/bridges/ArekyerBridge.vala',
  'src/bridges/yavanna/BioEntityPopover.vala',
  'src/bridges/taniquetil/AlphaFoldBridgePopover.vala',
  'src/bridges/taniquetil/Structure3DWindow.vala',
  'src/core/pty_native.c',
  'src/services/GitService.vala',
  'src/services/GitHubService.vala',
  'src/services/RemoteSshService.vala',
  'src/lsp/LspClient.vala',
  'src/lsp/LspCompletionProvider.vala',
  'src/ui/TerminalPanel.vala',
  'src/ui/GitPanel.vala',
  'src/ui/GitHubPublishDialog.vala',
  'src/ui/RemoteSshDialog.vala',
  'src/bridges/elbereth/ClinicalBiostatsPopover.vala',
  'src/core/BelfalasExportBridge.vala',
  'src/core/ProvenanceAttestationService.vala',
  'src/ui/galaxy_auth_dialog.vala',
  'src/ui/galaxy_panel.vala',
  'src/ui/WebSyncAuthDialog.vala',
  'src/ui/WebSyncPanel.vala',
  'src/ui/PanelManagerDialog.vala',
  'src/core/layout/DockTypes.vala',
  'src/ui/PersistentPanelRegistry.vala',
  'src/ui/ShinyWindow.vala',
  'src/ui/RStudioDockGrid.vala',
  'src/ui/DataGridViewer.vala',
  'src/ui/EnvironmentController.vala',
  'src/ui/ElrondChatPanel.vala',
  'src/ui/ElrondChatWidgets.vala',
  'src/ui/LayoutSerializer.vala',
  'src/ui/WorkspaceDockManager.vala',
  'src/ui/new_project_dialog.vala',
  'src/ui/rproj_dialog.vala',
  'src/ui/MathChemEditorDialog.vala',
  'src/ui/LeanGeometryDialog.vala',
  'src/ui/MermaidFlowStudioDialog.vala',
  'src/ui/PresentationTemplateDialog.vala',
  'src/ui/LatexTemplateDialog.vala',
  'src/ui/OnboardingTourDialog.vala',
  'src/core/LatexTemplates.vala',
  'src/ui/CommandPaletteDialog.vala',
  'src/ui/PackagesRibbonBar.vala',
  'src/ui/InlineChunkOutputWidget.vala',
  'src/ui/RtfEditorView.vala',
  'src/ui/NativePreviewView.vala',
  'src/ui/WebViewFactory.vala',
  'src/ui/PreferencesDialog.vala',
  'src/ui/ThemeSelectorWidget.vala',
  'src/ui/AccentColorSelectorWidget.vala',
  'src/ui/PaletteSelectorWidget.vala',
  'src/ui/AiSettingsDialog.vala',
  'src/ui/ToolchainSetupDialog.vala',
  'src/ui/DatabaseManagerWindow.vala',
  'src/ui/DoiBibDialog.vala',
  'src/core/SettingsManager.vala',
  'src/core/EgressGuard.vala',
  'src/core/ThemePalettes.vala',
  'src/core/ReviewCommentModels.vala',
  'src/services/ReviewCommentService.vala',
  'src/ui/ReviewCommentsPanel.vala',
  'src/core/AiConfigManager.vala',
  'src/core/PlatformUtils.vala',
  'src/core/HostBridge.vala',
  'src/core/EnvDiscovery.vala',
  'src/core/ExecutionRouter.vala',
  'src/core/ToolchainManager.vala',
  'src/core/toolchain_native.c',
  'src/qual/QualModels.vala',
  'src/qual/QualSpanParser.vala',
  'src/qual/QualDatabase.vala',
  'src/qual/ProfileLoader.vala',
  'src/qual/QualWorkspaceService.vala',
  'src/qual/QualStatsEngine.vala',
  'src/qual/NetworkBuilder.vala',
  'src/qual/NetworkSerializers.vala',
  'src/bridges/cytoscape/CyRestClient.vala',
  'src/bridges/qual/QualSubsystemBridges.vala',
  'src/services/DocsRepositoryClient.vala',
  'src/ui/HelpHubPanel.vala',
  'src/ui/qual/CodebookSidebar.vala',
  'src/ui/qual/EvidenceMatrixView.vala',
  'src/ui/qual/BiostatDashboard.vala',
  'src/ui/qual/QualGraphView.vala',
  'src/ui/qual/QualWorkbenchPanel.vala',
)

executable('imladris',
  sources,
  resources,
  include_directories: core_inc,
  dependencies: deps,
  install: true
)

install_data(
  'data/io.github.Antux912012.Imladris.desktop',
  install_dir: get_option('datadir') / 'applications'
)

install_data(
  'data/io.github.Antux912012.Imladris.metainfo.xml',
  install_dir: get_option('datadir') / 'metainfo'
)

install_data(
  'data/io.github.Antux912012.Imladris.gschema.xml',
  install_dir: get_option('datadir') / 'glib-2.0' / 'schemas'
)

gnome.post_install(glib_compile_schemas: true)

install_data(
  'scripts/install-llama-server.sh',
  'scripts/qual_stats.R',
  install_dir: get_option('datadir') / 'imladris' / 'scripts'
)

install_subdir(
  'data/profiles',
  install_dir: get_option('datadir') / 'imladris'
)

install_subdir(
  'docs/manuals',
  install_dir: get_option('datadir') / 'imladris'
)

install_subdir(
  'data/icons/papirus',
  install_dir: get_option('datadir') / 'imladris' / 'icons'
)

install_subdir(
  'data/icons/ai-providers',
  install_dir: get_option('datadir') / 'imladris' / 'icons'
)

install_subdir(
  'data/icons/hicolor',
  install_dir: get_option('datadir') / 'icons'
)

install_subdir(
  'data/language-specs',
  install_dir: get_option('datadir') / 'imladris'
)

test_sources = files(
  'tests/test_mallorn_sandbox.vala',
  'src/core/frontmatter_parser.vala',
  'src/core/notebook_serializer.vala',
  'src/core/project_scaffolder.vala',
  'src/core/FormatProfile.vala',
  'src/core/NativeCore.vala',
  'src/core/MallornManager.vala',
  'src/core/MathChemEngine.vala',
  'src/core/LeanGeometryEngine.vala',
  'src/core/MermaidFlowEngine.vala',
  'src/core/QuartoExportEngine.vala',
  'src/core/RtfCodec.vala',
  'src/adapters/DocumentAdapter.vala',
  'src/services/SandboxController.vala',
  'src/services/PersistentSessionManager.vala',
  'src/services/HistoryManager.vala',
  'src/services/ExportService.vala',
  'src/core/export_native.c',
  'src/services/MediaHelper.vala',
  'src/core/ChunkParser.vala',
  'src/console/ReplBridge.vala',
  'src/editor/ChunkExecutionEngine.vala',
  'src/editor/CodeIntelliSenseEngine.vala',
  'src/ui/InlineChunkOutputWidget.vala',
  'src/core/PlatformUtils.vala',
  'src/core/HostBridge.vala',
  'src/core/EnvDiscovery.vala',
  'src/core/ExecutionRouter.vala',
  'src/core/ToolchainManager.vala',
  'src/core/SettingsManager.vala',
  'src/core/ThemePalettes.vala',
  'src/core/toolchain_native.c',
  'src/bridges/elbereth/ClinicalBiostatsPopover.vala',
)

test_exe = executable('test_mallorn_sandbox',
  test_sources,
  dependencies: deps,
  include_directories: core_inc,
)

test('mallorn_sandbox_tests', test_exe, timeout: 120)

ai_test_sources = files(
  'tests/test_ai_integration.vala',
  'src/core/AiConfigManager.vala',
  'src/core/SettingsManager.vala',
  'src/core/ThemePalettes.vala',
  'src/core/PlatformUtils.vala',
  'src/core/HostBridge.vala',
  'src/core/EnvDiscovery.vala',
  'src/core/ExecutionRouter.vala',
  'src/core/ToolchainManager.vala',
  'src/core/SettingsManager.vala',
  'src/core/ThemePalettes.vala',
  'src/core/toolchain_native.c',
  'src/core/NativeCore.vala',
  'src/core/ChunkParser.vala',
  'src/AiClient.vala',
  'src/ai/CopilotAuthService.vala',
  'src/ai/ElrondEngineController.vala',
  'src/ai/ElrondAgentLoop.vala',
  'src/ai/SulimoEngineBridge.vala',
  'src/ai/HarnessAndServerDetector.vala',
  'src/ai/ElrondHardwareProbe.vala',
  'src/ai/ElrondOptimizer.vala',
  'src/ai/LocalModelManager.vala',
  'src/ai/LocalEngineInstaller.vala',
  'src/editor/AiBufferEditHelper.vala',
)

ai_test_exe = executable('test_ai_integration',
  ai_test_sources,
  dependencies: deps,
  include_directories: core_inc,
)

test('ai_integration_tests', ai_test_exe, timeout: 30)

plugin_test_sources = files(
  'tests/test_plugin_engine.vala',
  'src/plugins/PluginManager.vala',
  'src/core/frontmatter_parser.vala',
  'src/core/notebook_serializer.vala',
  'src/core/project_scaffolder.vala',
  'src/core/FormatProfile.vala',
  'src/core/NativeCore.vala',
  'src/core/MallornManager.vala',
  'src/core/MathChemEngine.vala',
  'src/core/LeanGeometryEngine.vala',
  'src/core/MermaidFlowEngine.vala',
  'src/core/QuartoExportEngine.vala',
  'src/core/RtfCodec.vala',
  'src/adapters/DocumentAdapter.vala',
  'src/services/SandboxController.vala',
  'src/services/PersistentSessionManager.vala',
  'src/services/HistoryManager.vala',
  'src/services/ExportService.vala',
  'src/core/export_native.c',
  'src/services/MediaHelper.vala',
  'src/core/ChunkParser.vala',
  'src/editor/CodeIntelliSenseEngine.vala',
  'src/ui/InlineChunkOutputWidget.vala',
  'src/core/PlatformUtils.vala',
  'src/core/HostBridge.vala',
  'src/core/EnvDiscovery.vala',
  'src/core/ExecutionRouter.vala',
  'src/core/ToolchainManager.vala',
  'src/core/SettingsManager.vala',
  'src/core/ThemePalettes.vala',
  'src/core/toolchain_native.c',
)

plugin_test_exe = executable('test_plugin_engine',
  plugin_test_sources,
  dependencies: deps,
  include_directories: core_inc,
)

test('plugin_engine_tests', plugin_test_exe, timeout: 30)

dock_test_sources = files(
  'tests/test_dock_environment.vala',
  'src/core/frontmatter_parser.vala',
  'src/core/notebook_serializer.vala',
  'src/core/project_scaffolder.vala',
  'src/core/FormatProfile.vala',
  'src/core/NativeCore.vala',
  'src/core/MallornManager.vala',
  'src/core/MathChemEngine.vala',
  'src/core/LeanGeometryEngine.vala',
  'src/core/MermaidFlowEngine.vala',
  'src/core/QuartoExportEngine.vala',
  'src/core/RtfCodec.vala',
  'src/adapters/DocumentAdapter.vala',
  'src/services/SandboxController.vala',
  'src/services/PersistentSessionManager.vala',
  'src/services/HistoryManager.vala',
  'src/services/ExportService.vala',
  'src/core/export_native.c',
  'src/services/MediaHelper.vala',
  'src/core/ChunkParser.vala',
  'src/editor/CodeIntelliSenseEngine.vala',
  'src/ui/InlineChunkOutputWidget.vala',
  'src/core/PlatformUtils.vala',
  'src/core/HostBridge.vala',
  'src/core/EnvDiscovery.vala',
  'src/core/ExecutionRouter.vala',
  'src/core/ToolchainManager.vala',
  'src/core/toolchain_native.c',
  'src/core/layout/DockTypes.vala',
  'src/core/SettingsManager.vala',
  'src/core/ThemePalettes.vala',
  'src/ui/LayoutSerializer.vala',
  'src/ui/DataGridViewer.vala',
  'src/ui/EnvironmentController.vala',
)

dock_test_exe = executable('test_dock_environment',
  dock_test_sources,
  dependencies: deps,
  include_directories: core_inc,
)

test('dock_environment_tests', dock_test_exe, timeout: 30)

zotero_test_sources = files(
  'tests/test_zotero_service.vala',
  'src/services/ZoteroService.vala',
  'src/services/DoiBibService.vala',
  'src/services/DatabaseService.vala',
  'src/core/PlatformUtils.vala',
  'src/core/HostBridge.vala',
  'src/core/EnvDiscovery.vala',
  'src/core/ExecutionRouter.vala',
  'src/core/ToolchainManager.vala',
  'src/core/SettingsManager.vala',
  'src/core/EgressGuard.vala',
  'src/core/ThemePalettes.vala',
  'src/core/toolchain_native.c',
)

zotero_test_exe = executable('test_zotero_service',
  zotero_test_sources,
  dependencies: deps,
  include_directories: core_inc,
  vala_args: ['--target-glib=2.76'],
)

test('zotero_service_tests', zotero_test_exe, timeout: 30)

shiny_test_sources = files(
  'tests/test_shiny_service.vala',
  'src/services/ShinyService.vala',
  'src/core/frontmatter_parser.vala',
  'src/core/notebook_serializer.vala',
  'src/core/project_scaffolder.vala',
  'src/core/FormatProfile.vala',
  'src/core/NativeCore.vala',
  'src/core/MallornManager.vala',
  'src/core/PlatformUtils.vala',
  'src/core/HostBridge.vala',
  'src/core/EnvDiscovery.vala',
  'src/core/ExecutionRouter.vala',
  'src/core/ToolchainManager.vala',
  'src/core/SettingsManager.vala',
  'src/core/ThemePalettes.vala',
  'src/core/toolchain_native.c',
  'src/services/SandboxController.vala',
  'src/services/PersistentSessionManager.vala',
  'src/services/HistoryManager.vala',
  'src/services/ExportService.vala',
  'src/core/export_native.c',
  'src/services/MediaHelper.vala',
  'src/core/MathChemEngine.vala',
  'src/core/LeanGeometryEngine.vala',
  'src/core/MermaidFlowEngine.vala',
  'src/core/RtfCodec.vala',
  'src/adapters/DocumentAdapter.vala',
  'src/core/ChunkParser.vala',
)

shiny_test_exe = executable('test_shiny_service',
  shiny_test_sources,
  dependencies: deps,
  include_directories: core_inc,
)

test('shiny_service_tests', shiny_test_exe, timeout: 30)

galaxy_test_sources = files(
  'tests/test_galaxy_bridge.vala',
  'src/bridges/galaxy_models.vala',
  'src/bridges/galaxy_chunk_generator.vala',
  'src/bridges/galaxy_client.vala',
  'src/bridges/ArekyerBridge.vala',
  'src/core/BelfalasExportBridge.vala',
  'src/core/frontmatter_parser.vala',
  'src/core/ProvenanceAttestationService.vala',
  'src/core/PlatformUtils.vala',
  'src/core/HostBridge.vala',
  'src/core/EnvDiscovery.vala',
  'src/core/ExecutionRouter.vala',
  'src/core/ToolchainManager.vala',
  'src/core/SettingsManager.vala',
  'src/core/EgressGuard.vala',
  'src/core/ThemePalettes.vala',
  'src/core/toolchain_native.c',
)

galaxy_test_exe = executable('test_galaxy_bridge',
  galaxy_test_sources,
  dependencies: deps,
  include_directories: core_inc,
  vala_args: ['--target-glib=2.76'],
)

test('galaxy_bridge_tests', galaxy_test_exe, timeout: 30)

format_test_exe = executable('test_format_profile',
  files(
    'tests/test_format_profile.vala',
    'src/core/frontmatter_parser.vala',
    'src/core/notebook_serializer.vala',
    'src/core/project_scaffolder.vala',
    'src/core/FormatProfile.vala',
    'src/core/NativeCore.vala',
    'src/core/MallornManager.vala',
    'src/core/MathChemEngine.vala',
  'src/core/LeanGeometryEngine.vala',
    'src/core/MermaidFlowEngine.vala',
    'src/core/PlatformUtils.vala',
  'src/core/HostBridge.vala',
  'src/core/EnvDiscovery.vala',
  'src/core/ExecutionRouter.vala',
    'src/core/ToolchainManager.vala',
    'src/core/toolchain_native.c',
    'src/core/RtfCodec.vala',
    'src/adapters/DocumentAdapter.vala',
    'src/services/SandboxController.vala',
    'src/services/WorkspaceStateManager.vala',
    'src/core/ChunkParser.vala',
  ),
  dependencies: deps,
  include_directories: core_inc,
)

test('format_profile_tests', format_test_exe, timeout: 30)

native_rendering_test_exe = executable('test_native_rendering',
  files(
    'tests/test_native_rendering.vala',
    'src/core/frontmatter_parser.vala',
    'src/core/notebook_serializer.vala',
    'src/core/project_scaffolder.vala',
    'src/core/FormatProfile.vala',
    'src/core/NativeCore.vala',
    'src/core/MallornManager.vala',
    'src/core/MathChemEngine.vala',
  'src/core/LeanGeometryEngine.vala',
    'src/core/MermaidFlowEngine.vala',
    'src/core/PlatformUtils.vala',
  'src/core/HostBridge.vala',
  'src/core/EnvDiscovery.vala',
  'src/core/ExecutionRouter.vala',
    'src/core/ToolchainManager.vala',
  'src/core/SettingsManager.vala',
  'src/core/ThemePalettes.vala',
  'src/core/toolchain_native.c',
    'src/services/SandboxController.vala',
    'src/core/ChunkParser.vala',
    'src/core/LatexTemplates.vala',
    'src/core/RtfCodec.vala',
    'src/adapters/DocumentAdapter.vala',
    'src/services/ExportService.vala',
    'src/core/export_native.c',
  ),
  dependencies: deps,
  include_directories: core_inc,
)

test('native_rendering_tests', native_rendering_test_exe, timeout: 30)

exec_sec_test_exe = executable('test_execution_and_security',
  files(
    'tests/test_execution_and_security.vala',
    'src/McpServer.vala',
    'src/core/PlatformUtils.vala',
  'src/core/HostBridge.vala',
  'src/core/EnvDiscovery.vala',
  'src/core/ExecutionRouter.vala',
    'src/core/ToolchainManager.vala',
    'src/core/SettingsManager.vala',
    'src/core/ThemePalettes.vala',
  'src/core/toolchain_native.c',
    'src/core/NativeCore.vala',
    'src/core/FormatProfile.vala',
    'src/core/ChunkParser.vala',
    'src/core/frontmatter_parser.vala',
    'src/core/notebook_serializer.vala',
    'src/core/project_scaffolder.vala',
    'src/core/MallornManager.vala',
    'src/core/MathChemEngine.vala',
  'src/core/LeanGeometryEngine.vala',
    'src/core/MermaidFlowEngine.vala',
    'src/core/RtfCodec.vala',
    'src/adapters/DocumentAdapter.vala',
    'src/services/SandboxController.vala',
    'src/services/RecoveryService.vala',
    'src/services/ExportService.vala',
  'src/core/export_native.c',
    'src/services/PersistentSessionManager.vala',
    'src/runners/LatexBuildRunner.vala',
    'src/runners/TypeScriptRunner.vala',
  'src/runners/LeanRunner.vala',
    'src/editor/CodeIntelliSenseEngine.vala',
    'src/services/PackageIndexCache.vala',
    'src/ui/PackagesRibbonBar.vala',
  ),
  dependencies: deps,
  include_directories: core_inc,
)

test('execution_and_security_tests', exec_sec_test_exe, timeout: 30)

web_sync_test_exe = executable('test_web_sync',
  files(
    'tests/test_web_sync.vala',
    'src/bridges/WebSyncModels.vala',
    'src/bridges/WebSyncClient.vala',
    'src/services/WebSyncService.vala',
    'src/core/SettingsManager.vala',
    'src/core/ThemePalettes.vala',
    'src/core/PlatformUtils.vala',
    'src/core/HostBridge.vala',
    'src/core/EnvDiscovery.vala',
    'src/core/ExecutionRouter.vala',
    'src/core/ToolchainManager.vala',
    'src/core/toolchain_native.c',
  ),
  dependencies: deps,
  include_directories: core_inc,
  vala_args: ['--target-glib=2.76'],
)

test('web_sync_tests', web_sync_test_exe, timeout: 30)

review_comments_test_exe = executable('test_review_comments',
  files(
    'tests/test_review_comments.vala',
    'src/core/ReviewCommentModels.vala',
  ),
  dependencies: deps,
  include_directories: core_inc,
)

test('review_comments_tests', review_comments_test_exe, timeout: 30)

qual_p1_test_exe = executable('test_qual_phase1',
  files(
    'tests/test_qual_phase1.vala',
    'src/qual/QualModels.vala',
    'src/qual/QualSpanParser.vala',
    'src/qual/QualDatabase.vala',
    'src/qual/ProfileLoader.vala',
  ),
  dependencies: deps,
)
test('qual_phase1_tests', qual_p1_test_exe, timeout: 30)

qual_p2_test_exe = executable('test_qual_phase2',
  files(
    'tests/test_qual_phase2.vala',
    'src/qual/QualModels.vala',
    'src/qual/QualSpanParser.vala',
    'src/qual/QualDatabase.vala',
    'src/qual/ProfileLoader.vala',
    'src/qual/QualWorkspaceService.vala',
  ),
  dependencies: deps,
)
test('qual_phase2_tests', qual_p2_test_exe, timeout: 60)

qual_p3_test_exe = executable('test_qual_phase3',
  files(
    'tests/test_qual_phase3.vala',
    'src/qual/QualModels.vala',
    'src/qual/QualStatsEngine.vala',
  ),
  dependencies: deps,
)
test('qual_phase3_tests', qual_p3_test_exe, timeout: 30)

qual_p4_test_exe = executable('test_qual_phase4',
  files(
    'tests/test_qual_phase4.vala',
    'src/qual/QualModels.vala',
    'src/qual/QualSpanParser.vala',
    'src/qual/QualDatabase.vala',
    'src/qual/ProfileLoader.vala',
    'src/qual/QualWorkspaceService.vala',
    'src/qual/NetworkBuilder.vala',
    'src/qual/NetworkSerializers.vala',
    'src/bridges/cytoscape/CyRestClient.vala',
    'src/core/PlatformUtils.vala',
    'src/core/HostBridge.vala',
    'src/core/EnvDiscovery.vala',
    'src/core/ExecutionRouter.vala',
    'src/core/ToolchainManager.vala',
    'src/core/SettingsManager.vala',
    'src/core/EgressGuard.vala',
    'src/core/ThemePalettes.vala',
    'src/core/toolchain_native.c',
  ),
  dependencies: deps,
  include_directories: core_inc,
  vala_args: ['--target-glib=2.76'],
)
test('qual_phase4_tests', qual_p4_test_exe, timeout: 30)

qual_p5_test_exe = executable('test_qual_phase5',
  files(
    'tests/test_qual_phase5.vala',
    'src/qual/QualModels.vala',
    'src/qual/QualSpanParser.vala',
    'src/qual/QualDatabase.vala',
    'src/qual/ProfileLoader.vala',
    'src/qual/QualWorkspaceService.vala',
    'src/qual/QualStatsEngine.vala',
    'src/qual/NetworkBuilder.vala',
    'src/qual/NetworkSerializers.vala',
    'src/bridges/qual/QualSubsystemBridges.vala',
  ),
  dependencies: deps,
  vala_args: ['--target-glib=2.76'],
)
test('qual_phase5_tests', qual_p5_test_exe, timeout: 30)

qual_p6_test_exe = executable('test_qual_phase6',
  files(
    'tests/test_qual_phase6.vala',
    'src/services/DocsRepositoryClient.vala',
  ),
  dependencies: deps,
  vala_args: ['--target-glib=2.76'],
)
test('qual_phase6_tests', qual_p6_test_exe, timeout: 30)

bioinf_core_test_exe = executable('test_bioinf_core',
  files(
    'tests/test_bioinf_core.vala',
    'src/core/pty_native.c',
    'src/core/PlatformUtils.vala',
    'src/core/HostBridge.vala',
    'src/core/EnvDiscovery.vala',
    'src/core/ExecutionRouter.vala',
    'src/core/ToolchainManager.vala',
    'src/core/SettingsManager.vala',
    'src/core/ThemePalettes.vala',
    'src/core/toolchain_native.c',
    'src/services/GitService.vala',
    'src/services/RemoteSshService.vala',
    'src/lsp/LspClient.vala',
  ),
  dependencies: deps,
  include_directories: core_inc,
  vala_args: ['--target-glib=2.76'],
)
test('bioinf_core_tests', bioinf_core_test_exe, timeout: 30)




