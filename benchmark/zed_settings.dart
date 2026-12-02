// @dart = 3.13

// Zed's `settings.json`, if it were built with Typed Config.
// Source: https://github.com/zed-industries/zed/blob/main/assets/settings/default.json
//
// Schema stats:
//   - 228 top-level keys (170 direct entries + 58 top-level groups)
//   - 110 nested ConfigGroups (max group nesting depth: 3)
//   - 561 total entries (507 define, 10 defineEnum, 19 defineList, 25 defineMap)
//   - 3 enums, 4 value objects, 45 built-in language defaults
//   - ~30 KB serialized JSON when all defaults are saved

import 'package:collection/collection.dart';
import 'package:typed_config/typed_config.dart';

// ====== Root Schema ==============================================================================

final class Settings(super.builder) extends TypedConfig {
  // Theme & Typography
  final theme = builder.group('theme', ThemeConfig.new);
  final iconTheme = builder.define('icon_theme', 'Zed (Default)');
  final baseKeymap = builder.define('base_keymap', 'Zed');
  final bufferFontFamily = builder.define('buffer_font_family', '.ZedMono');
  final bufferFontFallbacks = builder.define<List<String>?>(
    'buffer_font_fallbacks',
    null,
    fromJson: (v) => v == null ? null : List<String>.from(v as List),
    toJson: (v) => v,
  );
  final bufferFontFeatures = builder.defineMap<String, bool>('buffer_font_features', const {});
  final bufferFontSize = builder.define('buffer_font_size', 15);
  final bufferFontWeight = builder.define('buffer_font_weight', 400);
  final bufferLineHeight = builder.define('buffer_line_height', 'comfortable');
  final uiFontFamily = builder.define('ui_font_family', '.ZedSans');
  final uiFontFallbacks = builder.define<List<String>?>(
    'ui_font_fallbacks',
    null,
    fromJson: (v) => v == null ? null : List<String>.from(v as List),
    toJson: (v) => v,
  );
  final uiFontFeatures = builder.defineMap<String, bool>('ui_font_features', const {'calt': false});
  final uiFontWeight = builder.define('ui_font_weight', 400);
  final uiFontSize = builder.define('ui_font_size', 16);
  final agentUiFontFamily = builder.define<String?>('agent_ui_font_family', null);
  final agentUiFontSize = builder.define<double?>('agent_ui_font_size', null);
  final agentBufferFontFamily = builder.define<String?>('agent_buffer_font_family', null);
  final agentBufferFontSize = builder.define('agent_buffer_font_size', 12);
  final gitCommitBufferFontSize = builder.define('git_commit_buffer_font_size', 12);
  final mermaidFontFamily = builder.define<String?>('mermaid_font_family', null);

  // Panes, Layout & Previews
  final unnecessaryCodeFade = builder.define('unnecessary_code_fade', 0.3);
  final activePaneModifiers = builder.group('active_pane_modifiers', ActivePaneModifiersConfig.new);
  final bottomDockLayout = builder.define('bottom_dock_layout', 'contained');
  final paneSplitDirectionHorizontal = builder.define('pane_split_direction_horizontal', 'down');
  final paneSplitDirectionVertical = builder.define('pane_split_direction_vertical', 'right');
  final centeredLayout = builder.group('centered_layout', CenteredLayoutConfig.new);
  final imageViewer = builder.group('image_viewer', ImageViewerConfig.new);
  final markdownPreview = builder.group('markdown_preview', MarkdownPreviewConfig.new);

  // Window, Session & Input
  final multiCursorModifier = builder.define('multi_cursor_modifier', 'alt');
  final vimMode = builder.define('vim_mode', false);
  final helixMode = builder.define('helix_mode', false);
  final hoverPopoverEnabled = builder.define('hover_popover_enabled', true);
  final hoverPopoverDelay = builder.define('hover_popover_delay', 300);
  final hoverPopoverSticky = builder.define('hover_popover_sticky', true);
  final hoverPopoverHidingDelay = builder.define('hover_popover_hiding_delay', 300);
  final confirmQuit = builder.define('confirm_quit', false);
  final restoreOnStartup = builder.define('restore_on_startup', 'last_session');
  final cliDefaultOpenBehavior = builder.define('cli_default_open_behavior', 'existing_window');
  final defaultOpenBehavior = builder.define('default_open_behavior', 'existing_window');
  final restoreOnFileReopen = builder.define('restore_on_file_reopen', true);
  final revealIfOpen = builder.define('reveal_if_open', false);
  final closeOnFileDelete = builder.define('close_on_file_delete', false);
  final closePanelOnToggle = builder.define('close_panel_on_toggle', false);
  final dropTargetSize = builder.define('drop_target_size', 0.2);
  final whenClosingWithNoTabs = builder.define('when_closing_with_no_tabs', 'platform_default');
  final onNewWindow = builder.define('on_new_window', 'launchpad');
  final onLastWindowClosed = builder.define('on_last_window_closed', 'platform_default');
  final textRenderingMode = builder.define('text_rendering_mode', 'platform_default');
  final useDisplayP3 = builder.define('use_display_p3', false);
  final zoomedPadding = builder.define('zoomed_padding', true);
  final windowTitleFormat = builder.define(
    'window_title_format',
    '\${projectName}\${separator}\${fileName}',
  );
  final windowTitleSeparator = builder.define('window_title_separator', ' — ');
  final windowDecorations = builder.define('window_decorations', 'client');
  final accessibleMode = builder.define('accessible_mode', false);
  final useSystemPathPrompts = builder.define('use_system_path_prompts', true);
  final useSystemPrompts = builder.define('use_system_prompts', true);

  // Cursor, Highlights & Completions
  final cursorBlink = builder.define('cursor_blink', true);
  final cursorShape = builder.defineEnum(
    'cursor_shape',
    CursorShape.bar,
    values: CursorShape.values,
  );
  final cursorAnimation = builder.group('cursor_animation', CursorAnimationConfig.new);
  final hideMouse = builder.define('hide_mouse', 'on_typing_and_action');
  final reduceMotion = builder.define('reduce_motion', 'off');
  final focusFollowsMouse = builder.group('focus_follows_mouse', FocusFollowsMouseConfig.new);
  final snippetSortOrder = builder.define('snippet_sort_order', 'inline');
  final currentLineHighlight = builder.define('current_line_highlight', 'all');
  final selectionHighlight = builder.define('selection_highlight', true);
  final roundedSelection = builder.define('rounded_selection', true);
  final lspHighlightDebounce = builder.define('lsp_highlight_debounce', 75);
  final minimumContrastForHighlights = builder.define('minimum_contrast_for_highlights', 45);
  final showCompletionsOnInput = builder.define('show_completions_on_input', true);
  final showCompletionDocumentation = builder.define('show_completion_documentation', true);
  final colorizeBrackets = builder.define('colorize_brackets', false);
  final completionMenuScrollbar = builder.define('completion_menu_scrollbar', 'never');
  final completionDetailAlignment = builder.define('completion_detail_alignment', 'left');
  final completionMenuItemKind = builder.define('completion_menu_item_kind', 'off');
  final diffViewStyle = builder.define('diff_view_style', 'split');
  final minimumSplitDiffWidth = builder.define('minimum_split_diff_width', 100);
  final autoSignatureHelp = builder.define('auto_signature_help', false);
  final languageDetection = builder.define('language_detection', true);
  final showSignatureHelpAfterEdits = builder.define('show_signature_help_after_edits', false);
  final inlineCodeActions = builder.define('inline_code_actions', true);
  final dragAndDropSelection = builder.group(
    'drag_and_drop_selection',
    DragAndDropSelectionConfig.new,
  );
  final codeLens = builder.define('code_lens', 'off');
  final goToDefinitionFallback = builder.define('go_to_definition_fallback', 'find_all_references');
  final goToDefinitionScrollStrategy = builder.define('go_to_definition_scroll_strategy', 'center');
  final lspResultsLocation = builder.define('lsp_results_location', 'multi_buffer');
  final diagnosticsMaxSeverity = builder.define('diagnostics_max_severity', 'all');

  // Editing, Wrapping & Indentation
  final showWrapGuides = builder.define('show_wrap_guides', true);
  final wrapGuides = builder.defineList<int>('wrap_guides', const []);
  final redactPrivateValues = builder.define('redact_private_values', false);
  final expandExcerptLines = builder.define('expand_excerpt_lines', 5);
  final excerptContextLines = builder.define('excerpt_context_lines', 2);
  final privateFiles = builder.defineList<String>('private_files', const [
    '**/.env*',
    '**/*.pem',
    '**/*.key',
    '**/*.cert',
    '**/*.crt',
    '**/secrets.yml',
  ]);
  final useOnTypeFormat = builder.define('use_on_type_format', true);
  final useAutoclose = builder.define('use_autoclose', true);
  final useAutoSurround = builder.define('use_auto_surround', true);
  final autoIndent = builder.define('auto_indent', 'syntax_aware');
  final autoIndentOnPaste = builder.define('auto_indent_on_paste', true);
  final alwaysTreatBracketsAsAutoclosed = builder.define(
    'always_treat_brackets_as_autoclosed',
    false,
  );
  final allowRewrap = builder.define('allow_rewrap', 'in_comments');
  final showEditPredictions = builder.define('show_edit_predictions', true);
  final editPredictionsDisabledIn = builder.defineList<String>(
    'edit_predictions_disabled_in',
    const [],
  );
  final showWhitespaces = builder.define('show_whitespaces', 'selection');
  final whitespaceMap = builder.group('whitespace_map', WhitespaceMapConfig.new);

  // Calls, Toolbars & Chrome
  final calls = builder.group('calls', CallsConfig.new);
  final toolbar = builder.group('toolbar', ToolbarConfig.new);
  final useSystemWindowTabs = builder.define('use_system_window_tabs', false);
  final fullscreenMode = builder.define('fullscreen_mode', 'native');
  final titleBar = builder.group('title_bar', TitleBarConfig.new);
  final audio = builder.group('audio', AudioConfig.new);

  // Scrollbar, Minimap, Gutter & Search
  final scrollbar = builder.group('scrollbar', ScrollbarConfig.new);
  final minimap = builder.group('minimap', MinimapConfig.new);
  final middleClickPaste = builder.define('middle_click_paste', true);
  final doubleClickInMultibuffer = builder.define('double_click_in_multibuffer', 'select');
  final gutter = builder.group('gutter', GutterConfig.new);
  final indentGuides = builder.group('indent_guides', IndentGuidesConfig.new);
  final scrollBeyondLastLine = builder.define('scroll_beyond_last_line', 'one_page');
  final verticalScrollMargin = builder.define('vertical_scroll_margin', 3);
  final autoscrollOnClicks = builder.define('autoscroll_on_clicks', false);
  final horizontalScrollMargin = builder.define('horizontal_scroll_margin', 5);
  final scrollSensitivity = builder.define('scroll_sensitivity', 1.0);
  final mouseWheelZoom = builder.define('mouse_wheel_zoom', false);
  final fastScrollSensitivity = builder.define('fast_scroll_sensitivity', 4.0);
  final stickyScroll = builder.group('sticky_scroll', StickyScrollConfig.new);
  final relativeLineNumbers = builder.define('relative_line_numbers', 'disabled');
  final searchWrap = builder.define('search_wrap', true);
  final search = builder.group('search', SearchConfig.new);
  final seedSearchQueryFromCursor = builder.define('seed_search_query_from_cursor', 'always');
  final useSmartcaseSearch = builder.define('use_smartcase_search', false);
  final inlayHints = builder.group('inlay_hints', InlayHintsConfig.new);
  final resizeAllPanelsInDock = builder.defineList<String>('resize_all_panels_in_dock', const [
    'left',
  ]);

  // Panels & Agent
  final projectPanel = builder.group('project_panel', ProjectPanelConfig.new);
  final outlinePanel = builder.group('outline_panel', OutlinePanelConfig.new);
  final collaborationPanel = builder.group('collaboration_panel', CollaborationPanelConfig.new);
  final gitGraph = builder.group('git_graph', GitGraphConfig.new);
  final gitPanel = builder.group('git_panel', GitPanelConfig.new);
  final agent = builder.group('agent', AgentConfig.new);

  // LSP, Tabs & File Finder
  final showCallStatusIcon = builder.define('show_call_status_icon', true);
  final enableLanguageServer = builder.define('enable_language_server', true);
  final linkedEdits = builder.define('linked_edits', true);
  final languageServers = builder.defineList<String>('language_servers', const ['...']);
  final semanticTokens = builder.define('semantic_tokens', 'off');
  final documentFoldingRanges = builder.define('document_folding_ranges', 'off');
  final documentSymbols = builder.define('document_symbols', 'off');
  final autosave = builder.define('autosave', 'off');
  final maxTabs = builder.define<int?>('max_tabs', null);
  final tabBar = builder.group('tab_bar', TabBarConfig.new);
  final tabSwitcher = builder.group('tab_switcher', TabSwitcherConfig.new);
  final tabs = builder.group('tabs', TabsConfig.new);
  final previewTabs = builder.group('preview_tabs', PreviewTabsConfig.new);
  final callHierarchy = builder.group('call_hierarchy', CallHierarchyConfig.new);
  final commandPalette = builder.group('command_palette', CommandPaletteConfig.new);
  final fileFinder = builder.group('file_finder', FileFinderConfig.new);

  // Formatting, Telemetry & Diagnostics
  final removeTrailingWhitespaceOnSave = builder.define('remove_trailing_whitespace_on_save', true);
  final extendCommentOnNewline = builder.define('extend_comment_on_newline', true);
  final extendListOnNewline = builder.define('extend_list_on_newline', true);
  final indentListOnTab = builder.define('indent_list_on_tab', true);
  final ensureFinalNewlineOnSave = builder.define('ensure_final_newline_on_save', true);
  final lineEnding = builder.define('line_ending', 'detect');
  final formatOnSave = builder.define('format_on_save', 'off');
  final formatter = builder.define('formatter', 'auto');
  final softWrap = builder.define('soft_wrap', 'none');
  final softWrapIndent = builder.define('soft_wrap_indent', 'same');
  final preferredLineLength = builder.define('preferred_line_length', 80);
  final hardTabs = builder.define('hard_tabs', false);
  final tabSize = builder.define('tab_size', 4);
  final modelineLines = builder.define('modeline_lines', 5);
  final debuggers = builder.defineList<String>('debuggers', const []);
  final wordDiffEnabled = builder.define('word_diff_enabled', true);
  final telemetry = builder.group('telemetry', TelemetryConfig.new);
  final disableAi = builder.define('disable_ai', false);
  final autoUpdate = builder.define('auto_update', true);
  final lspDocumentColors = builder.define('lsp_document_colors', 'inlay');
  final lspDocumentLinks = builder.define('lsp_document_links', true);
  final diagnostics = builder.group('diagnostics', DiagnosticsConfig.new);

  // File Scanning & Git
  final fileScanExclusions = builder.defineList<String>('file_scan_exclusions', const [
    '**/.git',
    '**/.svn',
    '**/.hg',
    '**/.jj',
    '**/.sl',
    '**/.repo',
    '**/CVS',
    '**/.DS_Store',
    '**/Thumbs.db',
    '**/.classpath',
    '**/.settings',
  ]);
  final fileScanInclusions = builder.defineList<String>('file_scan_inclusions', const ['.env*']);
  final fileScanDepth = builder.define('file_scan_depth', 5);
  final scanSymlinks = builder.define('scan_symlinks', 'expanded');
  final hiddenFiles = builder.defineList<String>('hidden_files', const ['**/.*']);
  final readOnlyFiles = builder.defineList<String>('read_only_files', const []);
  final git = builder.group('git', GitConfig.new);
  final gitHostingProviders = builder.defineList<Map<String, dynamic>>(
    'git_hosting_providers',
    const [],
  );
  final loadDirenv = builder.define('load_direnv', 'direct');

  // Edit Predictions, Terminal & Tasks
  final editPredictions = builder.group('edit_predictions', EditPredictionsConfig.new);
  final journal = builder.group('journal', JournalConfig.new);
  final statusBar = builder.group('status_bar', StatusBarConfig.new);
  final terminal = builder.group('terminal', TerminalConfig.new);
  final codeActionsOnFormat = builder.defineMap<String, bool>('code_actions_on_format', const {});
  final tasks = builder.group('tasks', TasksConfig.new);

  // Extensions, Languages & Models
  final fileTypes = builder.defineMap<String, List<String>>(
    'file_types',
    const {
      'JSONC': [
        '**/.zed/*.json',
        '**/.vscode/**/*.json',
        '**/{zed,Zed}/{settings,keymap,tasks,debug}.json',
        'tsconfig*.json',
      ],
      'Markdown': ['.rules', '.cursorrules', '.windsurfrules', '.clinerules'],
      'Env': ['.env.*'],
    },
    valueFromJson: (v) => List<String>.from(v as List),
    valueToJson: (v) => v,
  );
  final node = builder.group('node', NodeConfig.new);
  final autoInstallExtensions = builder.defineMap<String, bool>('auto_install_extensions', const {
    'html': true,
  });
  final suggestExtensions = builder.define('suggest_extensions', true);
  final grantedExtensionCapabilities = builder.defineList<ExtensionCapability>(
    'granted_extension_capabilities',
    _defaultExtensionCapabilities,
    itemFromJson: ExtensionCapability.fromJson,
    itemToJson: (v) => v.toJson(),
  );
  final completions = builder.group('completions', CompletionsConfig.new);
  final languages = builder.defineMap<String, LanguageSettings>(
    'languages',
    _defaultLanguages,
    valueFromJson: LanguageSettings.fromJson,
    valueToJson: (v) => v.toJson(),
  );
  final copilot = builder.group('copilot', CopilotConfig.new);
  final languageModels = builder.group('language_models', LanguageModelsConfig.new);

  // Session, Tooling, Vim & Channels
  final session = builder.group('session', SessionConfig.new);
  final prettier = builder.group('prettier', PrettierConfig.new);
  final jsxTagAutoClose = builder.group('jsx_tag_auto_close', JsxTagAutoCloseConfig.new);
  final lsp = builder.defineMap<String, dynamic>('lsp', const {});
  final dap = builder.defineMap<String, dynamic>('dap', const {
    'CodeLLDB': {
      'env': {'RUST_LOG': 'info'},
    },
  });
  final globalLspSettings = builder.group('global_lsp_settings', GlobalLspSettingsConfig.new);
  final jupyter = builder.group('jupyter', JupyterConfig.new);
  final repl = builder.group('repl', ReplConfig.new);
  final vim = builder.group('vim', VimConfig.new);
  final whichKey = builder.group('which_key', WhichKeyConfig.new);
  final serverUrl = builder.define('server_url', 'https://zed.dev');
  final preview = builder.defineMap<String, dynamic>('preview', const {});
  final nightly = builder.group('nightly', NightlyConfig.new);
  final stable = builder.defineMap<String, dynamic>('stable', const {});
  final dev = builder.group('dev', DevConfig.new);
  final linux = builder.defineMap<String, dynamic>('linux', const {});
  final macos = builder.defineMap<String, dynamic>('macos', const {});
  final windows = builder.group('windows', WindowsConfig.new);
  final lineIndicatorFormat = builder.define('line_indicator_format', 'long');
  final proxy = builder.define('proxy', '');
  final commandAliases = builder.defineMap<String, String>('command_aliases', const {});
  final sshConnections = builder.defineList<Map<String, dynamic>>('ssh_connections', const []);
  final readSshConfig = builder.define('read_ssh_config', true);
  final contextServerTimeout = builder.define('context_server_timeout', 60);
  final contextServers = builder.defineMap<String, dynamic>('context_servers', const {});
  final agentServers = builder.defineMap<String, dynamic>('agent_servers', const {});
  final debugger = builder.group('debugger', DebuggerConfig.new);
  final profiles = builder.defineMap<String, dynamic>('profiles', const {});
  final log = builder.defineMap<String, dynamic>('log', const {});
  final instrumentation = builder.group('instrumentation', InstrumentationConfig.new);
}

// ====== Appearance & Layout Groups ===============================================================

final class ThemeConfig(super.builder) extends ConfigGroup {
  final mode = builder.defineEnum('mode', ThemeMode.system, values: ThemeMode.values);
  final light = builder.define('light', 'One Light');
  final dark = builder.define('dark', 'One Dark');
}

final class ActivePaneModifiersConfig(super.builder) extends ConfigGroup {
  final borderSize = builder.define('border_size', 0.0);
  final inactiveOpacity = builder.define('inactive_opacity', 1.0);
}

final class CenteredLayoutConfig(super.builder) extends ConfigGroup {
  final leftPadding = builder.define('left_padding', 0.2);
  final rightPadding = builder.define('right_padding', 0.2);
}

final class ImageViewerConfig(super.builder) extends ConfigGroup {
  final unit = builder.define('unit', 'binary');
}

final class MarkdownPreviewConfig(super.builder) extends ConfigGroup {
  final fontSize = builder.define<double?>('font_size', null);
  final fontFamily = builder.define<String?>('font_family', null);
  final codeFontFamily = builder.define<String?>('code_font_family', null);
  final headingFontWeight = builder.define('heading_font_weight', 600);
  final openMarkdownFilesInPreview = builder.define('open_markdown_files_in_preview', false);
  final limitContentWidth = builder.define('limit_content_width', true);
  final maxWidth = builder.define('max_width', 800);
}

// ====== Editor, Chrome & Navigation Groups =======================================================

final class CursorAnimationConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', false);
}

final class FocusFollowsMouseConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', false);
  final debounceMs = builder.define('debounce_ms', 250);
}

final class DragAndDropSelectionConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', true);
  final delay = builder.define('delay', 300);
}

final class WhitespaceMapConfig(super.builder) extends ConfigGroup {
  final space = builder.define('space', '•');
  final tab = builder.define('tab', '→');
}

final class CallsConfig(super.builder) extends ConfigGroup {
  final muteOnJoin = builder.define('mute_on_join', false);
  final shareOnJoin = builder.define('share_on_join', false);
}

final class ToolbarConfig(super.builder) extends ConfigGroup {
  final breadcrumbs = builder.define('breadcrumbs', true);
  final quickActions = builder.define('quick_actions', true);
  final selectionsMenu = builder.define('selections_menu', true);
  final agentReview = builder.define('agent_review', true);
  final codeActions = builder.define('code_actions', false);
}

final class TitleBarConfig(super.builder) extends ConfigGroup {
  final show = builder.define('show', 'always');
  final showBranchStatusIcon = builder.define('show_branch_status_icon', false);
  final showBranchName = builder.define('show_branch_name', true);
  final showWorktreeName = builder.define('show_worktree_name', true);
  final showProjectItems = builder.define('show_project_items', true);
  final showOnboardingBanner = builder.define('show_onboarding_banner', true);
  final showUserPicture = builder.define('show_user_picture', true);
  final showUserMenu = builder.define('show_user_menu', true);
  final showSignIn = builder.define('show_sign_in', true);
  final showMenus = builder.define('show_menus', false);
  final openMenusOnHover = builder.define('open_menus_on_hover', false);
  final buttonLayout = builder.define('button_layout', 'platform_default');
}

final class AudioConfig(super.builder) extends ConfigGroup {
  final experimentalOutputAudioDevice = builder.define<String?>(
    'experimental.output_audio_device',
    null,
  );
  final experimentalInputAudioDevice = builder.define<String?>(
    'experimental.input_audio_device',
    null,
  );
}

final class ScrollbarConfig(super.builder) extends ConfigGroup {
  final show = builder.define('show', 'auto');
  final cursors = builder.define('cursors', true);
  final gitDiff = builder.define('git_diff', true);
  final searchResults = builder.define('search_results', true);
  final selectedText = builder.define('selected_text', true);
  final selectedSymbol = builder.define('selected_symbol', true);
  final diagnostics = builder.define('diagnostics', 'all');
  final axes = builder.group('axes', ScrollbarAxesConfig.new);
}

final class ScrollbarAxesConfig(super.builder) extends ConfigGroup {
  final horizontal = builder.define('horizontal', true);
  final vertical = builder.define('vertical', true);
}

final class MinimapConfig(super.builder) extends ConfigGroup {
  final show = builder.define('show', 'never');
  final displayIn = builder.define('display_in', 'active_editor');
  final thumb = builder.define('thumb', 'always');
  final thumbBorder = builder.define('thumb_border', 'left_open');
  final currentLineHighlight = builder.define<String?>('current_line_highlight', null);
  final maxWidthColumns = builder.define('max_width_columns', 80);
}

final class GutterConfig(super.builder) extends ConfigGroup {
  final lineNumbers = builder.define('line_numbers', true);
  final runnables = builder.define('runnables', true);
  final bookmarks = builder.define('bookmarks', true);
  final breakpoints = builder.define('breakpoints', true);
  final folds = builder.define('folds', true);
  final minLineNumberDigits = builder.define('min_line_number_digits', 4);
  final gitGutterWidth = builder.define('git_gutter_width', 'default');
}

final class IndentGuidesConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', true);
  final lineWidth = builder.define('line_width', 1);
  final activeLineWidth = builder.define('active_line_width', 1);
  final coloring = builder.define('coloring', 'fixed');
  final backgroundColoring = builder.define('background_coloring', 'disabled');
}

final class StickyScrollConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', false);
}

final class SearchConfig(super.builder) extends ConfigGroup {
  final button = builder.define('button', true);
  final wholeWord = builder.define('whole_word', false);
  final caseSensitive = builder.define('case_sensitive', false);
  final includeIgnored = builder.define('include_ignored', false);
  final regex = builder.define('regex', false);
  final centerOnMatch = builder.define('center_on_match', false);
  final searchOnType = builder.define('search_on_type', true);
}

final class InlayHintsConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', false);
  final showTypeHints = builder.define('show_type_hints', true);
  final showParameterHints = builder.define('show_parameter_hints', true);
  final showValueHints = builder.define('show_value_hints', true);
  final showOtherHints = builder.define('show_other_hints', true);
  final showBackground = builder.define('show_background', false);
  final editDebounceMs = builder.define('edit_debounce_ms', 700);
  final scrollDebounceMs = builder.define('scroll_debounce_ms', 50);
  final toggleOnModifiersPress = builder.group(
    'toggle_on_modifiers_press',
    InlayHintsToggleOnModifiersPressConfig.new,
  );
}

final class InlayHintsToggleOnModifiersPressConfig(super.builder) extends ConfigGroup {
  final control = builder.define('control', false);
  final shift = builder.define('shift', false);
  final alt = builder.define('alt', false);
  final platform = builder.define('platform', false);
  final function = builder.define('function', false);
}

// ====== Panels & Agent Groups ====================================================================

final class ProjectPanelConfig(super.builder) extends ConfigGroup {
  final button = builder.define('button', true);
  final hideGitignore = builder.define('hide_gitignore', false);
  final titleTooltipDelay = builder.define('title_tooltip_delay', 'default');
  final defaultWidth = builder.define('default_width', 240);
  final dock = builder.defineEnum('dock', DockPosition.right, values: DockPosition.values);
  final entrySpacing = builder.define('entry_spacing', 'comfortable');
  final fileIcons = builder.define('file_icons', true);
  final folderIndicator = builder.define('folder_indicator', 'icon');
  final gitStatus = builder.define('git_status', true);
  final indentSize = builder.define('indent_size', 20);
  final autoRevealEntries = builder.define('auto_reveal_entries', true);
  final startsOpen = builder.define('starts_open', true);
  final autoFoldDirs = builder.define('auto_fold_dirs', true);
  final boldFolderLabels = builder.define('bold_folder_labels', false);
  final scrollbar = builder.group('scrollbar', ProjectPanelScrollbarConfig.new);
  final showDiagnostics = builder.define('show_diagnostics', 'all');
  final stickyScroll = builder.define('sticky_scroll', true);
  final indentGuides = builder.group('indent_guides', ProjectPanelIndentGuidesConfig.new);
  final sortMode = builder.define('sort_mode', 'directories_first');
  final sortOrder = builder.define('sort_order', 'default');
  final diagnosticBadges = builder.define('diagnostic_badges', false);
  final gitStatusIndicator = builder.define('git_status_indicator', false);
  final dragAndDrop = builder.define('drag_and_drop', true);
  final hideRoot = builder.define('hide_root', false);
  final hideHidden = builder.define('hide_hidden', false);
  final autoOpen = builder.group('auto_open', ProjectPanelAutoOpenConfig.new);
}

final class ProjectPanelScrollbarConfig(super.builder) extends ConfigGroup {
  final show = builder.define<String?>('show', null);
  final horizontalScroll = builder.define('horizontal_scroll', true);
}

final class ProjectPanelIndentGuidesConfig(super.builder) extends ConfigGroup {
  final show = builder.define('show', 'always');
}

final class ProjectPanelAutoOpenConfig(super.builder) extends ConfigGroup {
  final onCreate = builder.define('on_create', true);
  final onPaste = builder.define('on_paste', true);
  final onDrop = builder.define('on_drop', true);
}

final class OutlinePanelConfig(super.builder) extends ConfigGroup {
  final button = builder.define('button', true);
  final defaultWidth = builder.define('default_width', 300);
  final dock = builder.defineEnum('dock', DockPosition.right, values: DockPosition.values);
  final fileIcons = builder.define('file_icons', true);
  final folderIndicator = builder.define('folder_indicator', 'icon');
  final gitStatus = builder.define('git_status', true);
  final indentSize = builder.define('indent_size', 20);
  final autoRevealEntries = builder.define('auto_reveal_entries', true);
  final autoFoldDirs = builder.define('auto_fold_dirs', true);
  final indentGuides = builder.group('indent_guides', OutlinePanelIndentGuidesConfig.new);
  final scrollbar = builder.group('scrollbar', OutlinePanelScrollbarConfig.new);
  final expandOutlinesWithDepth = builder.define('expand_outlines_with_depth', 100);
  final multiBufferHideSymbols = builder.define('multi_buffer_hide_symbols', false);
}

final class OutlinePanelIndentGuidesConfig(super.builder) extends ConfigGroup {
  final show = builder.define('show', 'always');
}

final class OutlinePanelScrollbarConfig(super.builder) extends ConfigGroup {
  final show = builder.define<String?>('show', null);
}

final class CollaborationPanelConfig(super.builder) extends ConfigGroup {
  final button = builder.define('button', true);
  final dock = builder.defineEnum('dock', DockPosition.right, values: DockPosition.values);
  final defaultWidth = builder.define('default_width', 240);
}

final class GitGraphConfig(super.builder) extends ConfigGroup {
  final dateStyle = builder.define('date_style', 'absolute');
}

final class GitPanelConfig(super.builder) extends ConfigGroup {
  final dateStyle = builder.define('date_style', 'relative');
  final button = builder.define('button', true);
  final dock = builder.defineEnum('dock', DockPosition.right, values: DockPosition.values);
  final defaultWidth = builder.define('default_width', 360);
  final statusStyle = builder.define('status_style', 'icon');
  final fileIcons = builder.define('file_icons', false);
  final folderIndicator = builder.define('folder_indicator', 'icon');
  final fallbackBranchName = builder.define('fallback_branch_name', 'main');
  final sortBy = builder.define('sort_by', 'path');
  final groupBy = builder.define('group_by', 'status');
  final collapseUntrackedDiff = builder.define('collapse_untracked_diff', false);
  final treeView = builder.define('tree_view', false);
  final startsOpen = builder.define('starts_open', false);
  final showCountBadge = builder.define('show_count_badge', false);
  final scrollbar = builder.defineMap<String, dynamic>('scrollbar', const {});
  final diffStats = builder.define('diff_stats', true);
  final commitTitleMaxLength = builder.define('commit_title_max_length', 0);
  final entryPrimaryClickAction = builder.define('entry_primary_click_action', 'project_diff');
  final commitEditor = builder.define('commit_editor', 'expanded');
}

final class AgentConfig(super.builder) extends ConfigGroup {
  final inlineAssistantUseStreamingTools = builder.define(
    'inline_assistant_use_streaming_tools',
    true,
  );
  final commitMessageIncludeProjectRules = builder.define(
    'commit_message_include_project_rules',
    true,
  );
  final enabled = builder.define('enabled', true);
  final button = builder.define('button', true);
  final dock = builder.defineEnum('dock', DockPosition.left, values: DockPosition.values);
  final flexible = builder.define('flexible', true);
  final maxIdleRetainedThreads = builder.define('max_idle_retained_threads', 5);
  final threadsSidebar = builder.group('threads_sidebar', AgentThreadsSidebarConfig.new);
  final defaultWidth = builder.define('default_width', 640);
  final defaultHeight = builder.define('default_height', 320);
  final limitContentWidth = builder.define('limit_content_width', true);
  final maxContentWidth = builder.define('max_content_width', 850);
  final defaultModel = builder.define<AgentModel>(
    'default_model',
    const AgentModel(provider: 'zed.dev', model: 'claude-sonnet-4', enableThinking: false),
    fromJson: AgentModel.fromJson,
    toJson: (v) => v.toJson(),
  );
  final modelParameters = builder.defineList<Map<String, dynamic>>('model_parameters', const []);
  final toolPermissions = builder.group('tool_permissions', AgentToolPermissionsConfig.new);
  final singleFileReview = builder.define('single_file_review', false);
  final autoCompact = builder.group('auto_compact', AgentAutoCompactConfig.new);
  final enableFeedback = builder.define('enable_feedback', true);
  final defaultProfile = builder.define('default_profile', 'write');
  final profiles = builder.defineMap<String, AgentProfile>(
    'profiles',
    _defaultAgentProfiles,
    valueFromJson: AgentProfile.fromJson,
    valueToJson: (v) => v.toJson(),
  );
  final notifyWhenAgentWaiting = builder.define('notify_when_agent_waiting', 'always');
  final playSoundWhenAgentDone = builder.define('play_sound_when_agent_done', 'never');
  final preventIdleSleep = builder.define('prevent_idle_sleep', true);
  final expandEditCard = builder.define('expand_edit_card', true);
  final expandTerminalCard = builder.define('expand_terminal_card', true);
  final terminalInitCommand = builder.define('terminal_init_command', '');
  final thinkingDisplay = builder.define('thinking_display', 'auto');
  final cancelGenerationOnTerminalStop = builder.define('cancel_generation_on_terminal_stop', true);
  final useModifierToSend = builder.define('use_modifier_to_send', false);
  final messageEditorMinLines = builder.define('message_editor_min_lines', 4);
  final showTurnStats = builder.define('show_turn_stats', false);
  final showMergeConflictIndicator = builder.define('show_merge_conflict_indicator', true);
  final autoGenerateThreadTitles = builder.define('auto_generate_thread_titles', true);
}

final class AgentThreadsSidebarConfig(super.builder) extends ConfigGroup {
  final position = builder.define('position', 'left');
  final defaultWidth = builder.define('default_width', 300);
  final autoOpen = builder.define('auto_open', true);
}

final class AgentToolPermissionsConfig(super.builder) extends ConfigGroup {
  final defaultValue = builder.define('default', 'confirm');
  final tools = builder.defineMap<String, dynamic>('tools', const {});
}

final class AgentAutoCompactConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', true);
  final threshold = builder.define('threshold', '90%');
}

// ====== Tabs, Finder & Diagnostics Groups ========================================================

final class TabBarConfig(super.builder) extends ConfigGroup {
  final show = builder.define('show', true);
  final showNavHistoryButtons = builder.define('show_nav_history_buttons', true);
  final showTabBarButtons = builder.define('show_tab_bar_buttons', true);
  final showPinnedTabsInSeparateRow = builder.define('show_pinned_tabs_in_separate_row', false);
}

final class TabSwitcherConfig(super.builder) extends ConfigGroup {
  final showFilePreview = builder.define('show_file_preview', true);
}

final class TabsConfig(super.builder) extends ConfigGroup {
  final gitStatus = builder.define('git_status', false);
  final closePosition = builder.define('close_position', 'right');
  final fileIcons = builder.define('file_icons', false);
  final showCloseButton = builder.define('show_close_button', 'hover');
  final activateOnClose = builder.define('activate_on_close', 'history');
  final showDiagnostics = builder.define('show_diagnostics', 'off');
}

final class PreviewTabsConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', true);
  final enablePreviewFromProjectPanel = builder.define('enable_preview_from_project_panel', true);
  final enablePreviewFromFileFinder = builder.define('enable_preview_from_file_finder', false);
  final enablePreviewFromMultibuffer = builder.define('enable_preview_from_multibuffer', true);
  final enablePreviewMultibufferFromCodeNavigation = builder.define(
    'enable_preview_multibuffer_from_code_navigation',
    false,
  );
  final enablePreviewFileFromCodeNavigation = builder.define(
    'enable_preview_file_from_code_navigation',
    true,
  );
  final enableKeepPreviewOnCodeNavigation = builder.define(
    'enable_keep_preview_on_code_navigation',
    false,
  );
}

final class CallHierarchyConfig(super.builder) extends ConfigGroup {
  final modalMaxWidth = builder.define('modal_max_width', 'medium');
}

final class CommandPaletteConfig(super.builder) extends ConfigGroup {
  final useCommandHistory = builder.define('use_command_history', true);
}

final class FileFinderConfig(super.builder) extends ConfigGroup {
  final fileIcons = builder.define('file_icons', true);
  final modalMaxWidth = builder.define('modal_max_width', 'small');
  final skipFocusForActiveInSearch = builder.define('skip_focus_for_active_in_search', true);
  final includeIgnored = builder.define('include_ignored', 'smart');
  final includeChannels = builder.define('include_channels', false);
  final prefillQueryFromSelection = builder.define('prefill_query_from_selection', false);
}

final class TelemetryConfig(super.builder) extends ConfigGroup {
  final diagnostics = builder.define('diagnostics', true);
  final metrics = builder.define('metrics', true);
  final anthropicRetention = builder.define('anthropic_retention', false);
}

final class DiagnosticsConfig(super.builder) extends ConfigGroup {
  final button = builder.define('button', true);
  final includeWarnings = builder.define('include_warnings', true);
  final lspPullDiagnostics = builder.group(
    'lsp_pull_diagnostics',
    DiagnosticsLspPullDiagnosticsConfig.new,
  );
  final inline = builder.group('inline', DiagnosticsInlineConfig.new);
}

final class DiagnosticsLspPullDiagnosticsConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', true);
  final debounceMs = builder.define('debounce_ms', 50);
}

final class DiagnosticsInlineConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', false);
  final updateDebounceMs = builder.define('update_debounce_ms', 150);
  final padding = builder.define('padding', 4);
  final minColumn = builder.define('min_column', 0);
  final maxSeverity = builder.define<String?>('max_severity', null);
}

// ====== Git Groups ===============================================================================

final class GitConfig(super.builder) extends ConfigGroup {
  final dateFormat = builder.define('date_format', 'locale');
  final disableGit = builder.define('disable_git', false);
  final enableStatus = builder.define('enable_status', true);
  final enableDiff = builder.define('enable_diff', true);
  final gitGutter = builder.define('git_gutter', 'tracked_files');
  final gutterDebounce = builder.define('gutter_debounce', 0);
  final inlineBlame = builder.group('inline_blame', GitInlineBlameConfig.new);
  final blame = builder.group('blame', GitBlameConfig.new);
  final branchPicker = builder.group('branch_picker', GitBranchPickerConfig.new);
  final stashPicker = builder.group('stash_picker', GitStashPickerConfig.new);
  final commitView = builder.group('commit_view', GitCommitViewConfig.new);
  final fileDiff = builder.group('file_diff', GitFileDiffConfig.new);
  final hunkStyle = builder.define('hunk_style', 'staged_hollow');
  final diffBase = builder.define('diff_base', 'head');
  final pathStyle = builder.define('path_style', 'file_name_first');
  final showStageRestoreButtons = builder.define('show_stage_restore_buttons', true);
  final worktreeDirectory = builder.define('worktree_directory', '../worktrees');
  final autoFetch = builder.group('auto_fetch', GitAutoFetchConfig.new);
}

final class GitInlineBlameConfig(super.builder) extends ConfigGroup {
  final dateStyle = builder.define('date_style', 'relative');
  final enabled = builder.define('enabled', true);
  final delayMs = builder.define('delay_ms', 0);
  final location = builder.define('location', 'inline');
  final padding = builder.define('padding', 7);
  final showCommitSummary = builder.define('show_commit_summary', false);
  final minColumn = builder.define('min_column', 0);
}

final class GitBlameConfig(super.builder) extends ConfigGroup {
  final dateStyle = builder.define('date_style', 'relative');
  final showAvatar = builder.define('show_avatar', true);
}

final class GitBranchPickerConfig(super.builder) extends ConfigGroup {
  final dateStyle = builder.define('date_style', 'relative');
  final showAuthorName = builder.define('show_author_name', true);
}

final class GitStashPickerConfig(super.builder) extends ConfigGroup {
  final dateStyle = builder.define('date_style', 'relative');
}

final class GitCommitViewConfig(super.builder) extends ConfigGroup {
  final expandDescription = builder.define('expand_description', false);
  final expandFiles = builder.define('expand_files', true);
}

final class GitFileDiffConfig(super.builder) extends ConfigGroup {
  final showFullFile = builder.define('show_full_file', true);
}

final class GitAutoFetchConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', false);
  final intervalSecs = builder.define('interval_secs', 60);
}

// ====== Edit Predictions, Terminal & Tasks Groups ================================================

final class EditPredictionsConfig(super.builder) extends ConfigGroup {
  final button = builder.define('button', true);
  final provider = builder.define('provider', 'zed');
  final disabledGlobs = builder.defineList<String>('disabled_globs', const [
    '**/.env*',
    '**/*.pem',
    '**/*.key',
    '**/*.cert',
    '**/*.crt',
    '**/.dev.vars',
    '**/secrets.yml',
    '**/.zed/settings.json',
    '/**/zed/settings.json',
    '/**/zed/keymap.json',
  ]);
  final mode = builder.define('mode', 'eager');
  final copilot = builder.group('copilot', EditPredictionsCopilotConfig.new);
  final codestral = builder.group('codestral', EditPredictionsCodestralConfig.new);
  final ollama = builder.group('ollama', EditPredictionsOllamaConfig.new);
  final openAiCompatibleApi = builder.group(
    'open_ai_compatible_api',
    EditPredictionsOpenAiCompatibleApiConfig.new,
  );
  final zed = builder.group('zed', EditPredictionsZedConfig.new);
  final mercury = builder.group('mercury', EditPredictionsMercuryConfig.new);
  final allowDataCollection = builder.define('allow_data_collection', 'default');
}

final class EditPredictionsCopilotConfig(super.builder) extends ConfigGroup {
  final proxy = builder.define<String?>('proxy', null);
  final proxyNoVerify = builder.define<bool?>('proxy_no_verify', null);
  final enableNextEditSuggestions = builder.define('enable_next_edit_suggestions', true);
  final predictionDebounce = builder.define('prediction_debounce', 75);
}

final class EditPredictionsCodestralConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'https://codestral.mistral.ai');
  final model = builder.define('model', 'codestral-latest');
  final maxTokens = builder.define('max_tokens', 150);
  final predictionDebounce = builder.define('prediction_debounce', 150);
}

final class EditPredictionsOllamaConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'http://localhost:11434');
  final model = builder.define('model', 'qwen2.5-coder:7b-base');
  final promptFormat = builder.define('prompt_format', 'infer');
  final maxOutputTokens = builder.define('max_output_tokens', 64);
  final predictionDebounce = builder.define('prediction_debounce', 0);
}

final class EditPredictionsOpenAiCompatibleApiConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', '');
  final model = builder.define('model', '');
  final promptFormat = builder.define('prompt_format', 'infer');
  final maxOutputTokens = builder.define('max_output_tokens', 64);
  final predictionDebounce = builder.define('prediction_debounce', 0);
}

final class EditPredictionsZedConfig(super.builder) extends ConfigGroup {
  final predictionDebounce = builder.define('prediction_debounce', 0);
}

final class EditPredictionsMercuryConfig(super.builder) extends ConfigGroup {
  final predictionDebounce = builder.define('prediction_debounce', 0);
}

final class JournalConfig(super.builder) extends ConfigGroup {
  final path = builder.define('path', '~');
  final hourFormat = builder.define('hour_format', 'hour12');
}

final class StatusBarConfig(super.builder) extends ConfigGroup {
  final experimentalShow = builder.define('experimental.show', true);
  final showActiveFile = builder.define('show_active_file', false);
  final activeLanguageButton = builder.define('active_language_button', true);
  final cursorPositionButton = builder.define('cursor_position_button', true);
  final lineEndingsButton = builder.define('line_endings_button', false);
  final activeEncodingButton = builder.define('active_encoding_button', 'non_utf8');
  final pendingKeystrokesIndicator = builder.define('pending_keystrokes_indicator', true);
}

final class TerminalConfig(super.builder) extends ConfigGroup {
  final shell = builder.define('shell', 'system');
  final dock = builder.defineEnum('dock', DockPosition.bottom, values: DockPosition.values);
  final startsOpen = builder.define('starts_open', false);
  final flexible = builder.define('flexible', true);
  final defaultWidth = builder.define('default_width', 640);
  final defaultHeight = builder.define('default_height', 320);
  final workingDirectory = builder.define('working_directory', 'current_project_directory');
  final blinking = builder.define('blinking', 'terminal_controlled');
  final cursorShape = builder.defineEnum(
    'cursor_shape',
    CursorShape.block,
    values: CursorShape.values,
  );
  final alternateScroll = builder.define('alternate_scroll', 'on');
  final optionAsMeta = builder.define('option_as_meta', false);
  final copyOnSelect = builder.define('copy_on_select', false);
  final keepSelectionOnCopy = builder.define('keep_selection_on_copy', true);
  final openLinksInMouseMode = builder.define('open_links_in_mouse_mode', true);
  final button = builder.define('button', true);
  final env = builder.defineMap<String, String>('env', const {});
  final lineHeight = builder.define('line_height', 'standard');
  final detectVenv = builder.group('detect_venv', TerminalDetectVenvConfig.new);
  final toolbar = builder.group('toolbar', TerminalToolbarConfig.new);
  final scrollbar = builder.group('scrollbar', TerminalScrollbarConfig.new);
  final fontWeight = builder.define('font_weight', 400);
  final maxScrollHistoryLines = builder.define('max_scroll_history_lines', 10000);
  final scrollMultiplier = builder.define('scroll_multiplier', 1.0);
  final minimumContrast = builder.define('minimum_contrast', 45);
  final pathHyperlinkRegexes = builder.defineList<dynamic>(
    'path_hyperlink_regexes',
    _defaultPathHyperlinkRegexes,
  );
  final pathHyperlinkTimeoutMs = builder.define('path_hyperlink_timeout_ms', 1);
  final showCountBadge = builder.define('show_count_badge', false);
  final bell = builder.define('bell', 'off');
}

final class TerminalDetectVenvConfig(super.builder) extends ConfigGroup {
  final onValue = builder.group('on', TerminalDetectVenvOnValueConfig.new);
}

final class TerminalDetectVenvOnValueConfig(super.builder) extends ConfigGroup {
  final directories = builder.defineList<String>('directories', const [
    '.env',
    'env',
    '.venv',
    'venv',
  ]);
  final activateScript = builder.define('activate_script', 'default');
  final condaManager = builder.define('conda_manager', 'auto');
}

final class TerminalToolbarConfig(super.builder) extends ConfigGroup {
  final breadcrumbs = builder.define('breadcrumbs', false);
}

final class TerminalScrollbarConfig(super.builder) extends ConfigGroup {
  final show = builder.define<String?>('show', null);
}

final class TasksConfig(super.builder) extends ConfigGroup {
  final variables = builder.defineMap<String, String>('variables', const {});
  final enabled = builder.define('enabled', true);
  final preferLsp = builder.define('prefer_lsp', true);
}

final class NodeConfig(super.builder) extends ConfigGroup {
  final ignoreSystemVersion = builder.define('ignore_system_version', false);
  final path = builder.define<String?>('path', null);
  final npmPath = builder.define<String?>('npm_path', null);
}

final class CompletionsConfig(super.builder) extends ConfigGroup {
  final words = builder.define('words', 'fallback');
  final wordsMinLength = builder.define('words_min_length', 3);
  final lsp = builder.define('lsp', true);
  final lspFetchTimeoutMs = builder.define('lsp_fetch_timeout_ms', 0);
  final lspInsertMode = builder.define('lsp_insert_mode', 'replace_suffix');
}

final class CopilotConfig(super.builder) extends ConfigGroup {
  final enterpriseUri = builder.define<String?>('enterprise_uri', null);
}

// ====== Language Models Groups ===================================================================

final class LanguageModelsConfig(super.builder) extends ConfigGroup {
  final anthropic = builder.group('anthropic', LanguageModelsAnthropicConfig.new);
  final anthropicCompatible = builder.group(
    'anthropic_compatible',
    LanguageModelsAnthropicCompatibleConfig.new,
  );
  final bedrock = builder.group('bedrock', LanguageModelsBedrockConfig.new);
  final google = builder.group('google', LanguageModelsGoogleConfig.new);
  final ollama = builder.group('ollama', LanguageModelsOllamaConfig.new);
  final llamaCpp = builder.group('llama.cpp', LanguageModelsLlamaCppConfig.new);
  final openai = builder.group('openai', LanguageModelsOpenaiConfig.new);
  final openaiCompatible = builder.group(
    'openai_compatible',
    LanguageModelsOpenaiCompatibleConfig.new,
  );
  final opencode = builder.group('opencode', LanguageModelsOpencodeConfig.new);
  final openRouter = builder.group('open_router', LanguageModelsOpenRouterConfig.new);
  final lmstudio = builder.group('lmstudio', LanguageModelsLmstudioConfig.new);
  final deepseek = builder.group('deepseek', LanguageModelsDeepseekConfig.new);
  final mistral = builder.group('mistral', LanguageModelsMistralConfig.new);
  final vercelAiGateway = builder.group(
    'vercel_ai_gateway',
    LanguageModelsVercelAiGatewayConfig.new,
  );
  final xAi = builder.group('x_ai', LanguageModelsXAiConfig.new);
  final zedDev = builder.group('zed.dev', LanguageModelsZedDevConfig.new);
}

final class LanguageModelsAnthropicConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'https://api.anthropic.com');
}

final class LanguageModelsAnthropicCompatibleConfig(super.builder) extends ConfigGroup;

final class LanguageModelsBedrockConfig(super.builder) extends ConfigGroup;

final class LanguageModelsGoogleConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'https://generativelanguage.googleapis.com');
}

final class LanguageModelsOllamaConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'http://localhost:11434');
}

final class LanguageModelsLlamaCppConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'http://localhost:8080');
}

final class LanguageModelsOpenaiConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'https://api.openai.com/v1');
}

final class LanguageModelsOpenaiCompatibleConfig(super.builder) extends ConfigGroup;

final class LanguageModelsOpencodeConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'https://opencode.ai/zen');
}

final class LanguageModelsOpenRouterConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'https://openrouter.ai/api/v1');
}

final class LanguageModelsLmstudioConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'http://localhost:1234/api/v0');
}

final class LanguageModelsDeepseekConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'https://api.deepseek.com/v1');
}

final class LanguageModelsMistralConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'https://api.mistral.ai/v1');
}

final class LanguageModelsVercelAiGatewayConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'https://ai-gateway.vercel.sh/v1');
}

final class LanguageModelsXAiConfig(super.builder) extends ConfigGroup {
  final apiUrl = builder.define('api_url', 'https://api.x.ai/v1');
}

final class LanguageModelsZedDevConfig(super.builder) extends ConfigGroup;

// ====== Tooling, Vim, Channels & Debugger Groups =================================================

final class SessionConfig(super.builder) extends ConfigGroup {
  final restoreUnsavedBuffers = builder.define('restore_unsaved_buffers', true);
  final trustAllWorktrees = builder.define('trust_all_worktrees', false);
}

final class PrettierConfig(super.builder) extends ConfigGroup {
  final allowed = builder.define('allowed', false);
  final plugins = builder.defineList<String>('plugins', const []);
  final parser = builder.define('parser', '');
}

final class JsxTagAutoCloseConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', true);
}

final class GlobalLspSettingsConfig(super.builder) extends ConfigGroup {
  final button = builder.define('button', true);
  final requestTimeout = builder.define('request_timeout', 120);
  final maxBufferLineLength = builder.define('max_buffer_line_length', 20000);
  final notifications = builder.group('notifications', GlobalLspSettingsNotificationsConfig.new);
  final semanticTokenRules = builder.defineList<Map<String, dynamic>>(
    'semantic_token_rules',
    const [],
  );
}

final class GlobalLspSettingsNotificationsConfig(super.builder) extends ConfigGroup {
  final dismissTimeoutMs = builder.define('dismiss_timeout_ms', 5000);
}

final class JupyterConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', true);
  final kernelSelections = builder.defineMap<String, String>('kernel_selections', const {});
}

final class ReplConfig(super.builder) extends ConfigGroup {
  final maxColumns = builder.define('max_columns', 128);
  final maxLines = builder.define('max_lines', 32);
  final outputMaxHeightLines = builder.define('output_max_height_lines', 0);
}

final class VimConfig(super.builder) extends ConfigGroup {
  final defaultMode = builder.define('default_mode', 'normal');
  final toggleRelativeLineNumbers = builder.define('toggle_relative_line_numbers', false);
  final useSystemClipboard = builder.define('use_system_clipboard', 'always');
  final useSmartcaseFind = builder.define('use_smartcase_find', false);
  final useRegexSearch = builder.define('use_regex_search', true);
  final gdefault = builder.define('gdefault', false);
  final highlightOnYankDuration = builder.define('highlight_on_yank_duration', 200);
  final customDigraphs = builder.defineMap<String, String>('custom_digraphs', const {});
  final showEditPredictionsInNormalMode = builder.define(
    'show_edit_predictions_in_normal_mode',
    false,
  );
  final cursorShape = builder.group('cursor_shape', VimCursorShapeConfig.new);
}

final class VimCursorShapeConfig(super.builder) extends ConfigGroup {
  final normal = builder.define('normal', 'block');
  final replace = builder.define('replace', 'underline');
  final visual = builder.define('visual', 'block');
  final insert = builder.define('insert', 'inherit');
}

final class WhichKeyConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', false);
  final delayMs = builder.define('delay_ms', 1000);
}

final class NightlyConfig(super.builder) extends ConfigGroup {
  final instrumentation = builder.group('instrumentation', NightlyInstrumentationConfig.new);
}

final class NightlyInstrumentationConfig(super.builder) extends ConfigGroup {
  final performanceProfiler = builder.group(
    'performance_profiler',
    NightlyInstrumentationPerformanceProfilerConfig.new,
  );
}

final class NightlyInstrumentationPerformanceProfilerConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', true);
}

final class DevConfig(super.builder) extends ConfigGroup {
  final instrumentation = builder.group('instrumentation', DevInstrumentationConfig.new);
}

final class DevInstrumentationConfig(super.builder) extends ConfigGroup {
  final performanceProfiler = builder.group(
    'performance_profiler',
    DevInstrumentationPerformanceProfilerConfig.new,
  );
}

final class DevInstrumentationPerformanceProfilerConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', true);
}

final class WindowsConfig(super.builder) extends ConfigGroup {
  final languages = builder.defineMap<String, LanguageSettings>(
    'languages',
    _defaultWindowsLanguages,
    valueFromJson: LanguageSettings.fromJson,
    valueToJson: (v) => v.toJson(),
  );
}

final class DebuggerConfig(super.builder) extends ConfigGroup {
  final steppingGranularity = builder.define('stepping_granularity', 'line');
  final saveBreakpoints = builder.define('save_breakpoints', true);
  final timeout = builder.define('timeout', 2000);
  final dock = builder.defineEnum('dock', DockPosition.bottom, values: DockPosition.values);
  final defaultWidth = builder.define('default_width', 300);
  final defaultHeight = builder.define('default_height', 300);
  final logDapCommunications = builder.define('log_dap_communications', true);
  final formatDapLogMessages = builder.define('format_dap_log_messages', true);
  final button = builder.define('button', true);
}

final class InstrumentationConfig(super.builder) extends ConfigGroup {
  final performanceProfiler = builder.group(
    'performance_profiler',
    InstrumentationPerformanceProfilerConfig.new,
  );
}

final class InstrumentationPerformanceProfilerConfig(super.builder) extends ConfigGroup {
  final enabled = builder.define('enabled', false);
}

// ====== Enums ====================================================================================

enum ThemeMode { system, light, dark }

enum DockPosition { left, right, bottom }

enum CursorShape { bar, block, underline, hollow }

// ====== Value Objects ============================================================================

final class const AgentModel({
  required final String provider,
  required final String model,
  required final bool enableThinking,
}) {
  factory AgentModel.fromJson(dynamic json) {
    final map = json as Map<String, dynamic>;
    return AgentModel(
      provider: map['provider'] as String,
      model: map['model'] as String,
      enableThinking: (map['enable_thinking'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'provider': provider,
    'model': model,
    'enable_thinking': enableThinking,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AgentModel &&
          provider == other.provider &&
          model == other.model &&
          enableThinking == other.enableThinking;

  @override
  int get hashCode => Object.hash(provider, model, enableThinking);
}

final class const AgentProfile({
  required final String name,
  final bool? enableAllContextServers,
  required final Map<String, bool> tools,
}) {
  factory AgentProfile.fromJson(dynamic json) {
    final map = json as Map<String, dynamic>;
    final rawTools = map['tools'] as Map? ?? const {};
    return AgentProfile(
      name: map['name'] as String,
      enableAllContextServers: map['enable_all_context_servers'] as bool?,
      tools: {for (final e in rawTools.entries) e.key.toString(): e.value as bool},
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    if (enableAllContextServers != null) 'enable_all_context_servers': enableAllContextServers,
    'tools': tools,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AgentProfile &&
          name == other.name &&
          enableAllContextServers == other.enableAllContextServers &&
          const MapEquality<String, bool>().equals(tools, other.tools);

  @override
  int get hashCode =>
      Object.hash(name, enableAllContextServers, const MapEquality<String, bool>().hash(tools));
}

final class const ExtensionCapability({
  required final String kind,
  final String? command,
  final List<String>? args,
  final String? host,
  final List<String>? path,
  final String? package,
}) {
  factory ExtensionCapability.fromJson(dynamic json) {
    final map = json as Map<String, dynamic>;
    return ExtensionCapability(
      kind: map['kind'] as String,
      command: map['command'] as String?,
      args: map['args'] == null ? null : List<String>.from(map['args'] as List),
      host: map['host'] as String?,
      path: map['path'] == null ? null : List<String>.from(map['path'] as List),
      package: map['package'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'kind': kind,
    if (command != null) 'command': command,
    if (args != null) 'args': args,
    if (host != null) 'host': host,
    if (path != null) 'path': path,
    if (package != null) 'package': package,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExtensionCapability &&
          kind == other.kind &&
          command == other.command &&
          const ListEquality<String>().equals(args, other.args) &&
          host == other.host &&
          const ListEquality<String>().equals(path, other.path) &&
          package == other.package;

  @override
  int get hashCode => Object.hash(
    kind,
    command,
    const ListEquality<String>().hash(args),
    host,
    const ListEquality<String>().hash(path),
    package,
  );
}

final class const LanguageSettings({
  final String? formatOnSave,
  final int? tabSize,
  final bool? hardTabs,
  final int? preferredLineLength,
  final String? softWrap,
  final String? allowRewrap,
  final bool? useOnTypeFormat,
  final bool? showEditPredictions,
  final bool? removeTrailingWhitespaceOnSave,
  final bool? ensureFinalNewlineOnSave,
  final List<String>? languageServers,
  final List<String>? debuggers,
  final Object? formatter,
  final Map<String, dynamic>? prettier,
  final Map<String, dynamic>? codeActionsOnFormat,
  final Map<String, dynamic>? completions,
}) {
  factory LanguageSettings.fromJson(dynamic json) {
    final map = json as Map<String, dynamic>;
    return LanguageSettings(
      formatOnSave: map['format_on_save'] as String?,
      tabSize: (map['tab_size'] as num?)?.toInt(),
      hardTabs: map['hard_tabs'] as bool?,
      preferredLineLength: (map['preferred_line_length'] as num?)?.toInt(),
      softWrap: map['soft_wrap'] as String?,
      allowRewrap: map['allow_rewrap'] as String?,
      useOnTypeFormat: map['use_on_type_format'] as bool?,
      showEditPredictions: map['show_edit_predictions'] as bool?,
      removeTrailingWhitespaceOnSave: map['remove_trailing_whitespace_on_save'] as bool?,
      ensureFinalNewlineOnSave: map['ensure_final_newline_on_save'] as bool?,
      languageServers: map['language_servers'] == null
          ? null
          : List<String>.from(map['language_servers'] as List),
      debuggers: map['debuggers'] == null ? null : List<String>.from(map['debuggers'] as List),
      formatter: map['formatter'],
      prettier: map['prettier'] == null ? null : Map<String, dynamic>.from(map['prettier'] as Map),
      codeActionsOnFormat: map['code_actions_on_format'] == null
          ? null
          : Map<String, dynamic>.from(map['code_actions_on_format'] as Map),
      completions: map['completions'] == null
          ? null
          : Map<String, dynamic>.from(map['completions'] as Map),
    );
  }

  Map<String, dynamic> toJson() => {
    if (formatOnSave != null) 'format_on_save': formatOnSave,
    if (tabSize != null) 'tab_size': tabSize,
    if (hardTabs != null) 'hard_tabs': hardTabs,
    if (preferredLineLength != null) 'preferred_line_length': preferredLineLength,
    if (softWrap != null) 'soft_wrap': softWrap,
    if (allowRewrap != null) 'allow_rewrap': allowRewrap,
    if (useOnTypeFormat != null) 'use_on_type_format': useOnTypeFormat,
    if (showEditPredictions != null) 'show_edit_predictions': showEditPredictions,
    if (removeTrailingWhitespaceOnSave != null)
      'remove_trailing_whitespace_on_save': removeTrailingWhitespaceOnSave,
    if (ensureFinalNewlineOnSave != null) 'ensure_final_newline_on_save': ensureFinalNewlineOnSave,
    if (languageServers != null) 'language_servers': languageServers,
    if (debuggers != null) 'debuggers': debuggers,
    if (formatter != null) 'formatter': formatter,
    if (prettier != null) 'prettier': prettier,
    if (codeActionsOnFormat != null) 'code_actions_on_format': codeActionsOnFormat,
    if (completions != null) 'completions': completions,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LanguageSettings &&
          formatOnSave == other.formatOnSave &&
          tabSize == other.tabSize &&
          hardTabs == other.hardTabs &&
          preferredLineLength == other.preferredLineLength &&
          softWrap == other.softWrap &&
          allowRewrap == other.allowRewrap &&
          useOnTypeFormat == other.useOnTypeFormat &&
          showEditPredictions == other.showEditPredictions &&
          removeTrailingWhitespaceOnSave == other.removeTrailingWhitespaceOnSave &&
          ensureFinalNewlineOnSave == other.ensureFinalNewlineOnSave &&
          const ListEquality<String>().equals(languageServers, other.languageServers) &&
          const ListEquality<String>().equals(debuggers, other.debuggers) &&
          const DeepCollectionEquality().equals(formatter, other.formatter) &&
          const DeepCollectionEquality().equals(prettier, other.prettier) &&
          const DeepCollectionEquality().equals(codeActionsOnFormat, other.codeActionsOnFormat) &&
          const DeepCollectionEquality().equals(completions, other.completions);

  @override
  int get hashCode => Object.hash(
    formatOnSave,
    tabSize,
    hardTabs,
    preferredLineLength,
    softWrap,
    allowRewrap,
    useOnTypeFormat,
    showEditPredictions,
    removeTrailingWhitespaceOnSave,
    ensureFinalNewlineOnSave,
    const ListEquality<String>().hash(languageServers),
    const ListEquality<String>().hash(debuggers),
    const DeepCollectionEquality().hash(formatter),
    const DeepCollectionEquality().hash(prettier),
    const DeepCollectionEquality().hash(codeActionsOnFormat),
    const DeepCollectionEquality().hash(completions),
  );
}

// ====== Extracted Default Collections ============================================================

const Map<String, LanguageSettings> _defaultLanguages = {
  'Astro': LanguageSettings(
    formatOnSave: 'on',
    languageServers: ['astro-language-server', '...'],
    prettier: {
      'allowed': true,
      'plugins': ['prettier-plugin-astro'],
    },
  ),
  'Blade': LanguageSettings(prettier: {'allowed': true}),
  'C': LanguageSettings(useOnTypeFormat: false, prettier: {'allowed': false}),
  'C++': LanguageSettings(useOnTypeFormat: false, prettier: {'allowed': false}),
  'CSharp': LanguageSettings(languageServers: ['roslyn', '!csharp-ls', '!omnisharp', '...']),
  'CSS': LanguageSettings(prettier: {'allowed': true}),
  'Dart': LanguageSettings(formatOnSave: 'on', tabSize: 2),
  'Diff': LanguageSettings(
    showEditPredictions: false,
    removeTrailingWhitespaceOnSave: false,
    ensureFinalNewlineOnSave: false,
  ),
  'EEx': LanguageSettings(
    formatOnSave: 'on',
    languageServers: ['elixir-ls', '!expert', '!dexter', '!next-ls', '!lexical', '...'],
  ),
  'Elixir': LanguageSettings(
    formatOnSave: 'on',
    languageServers: [
      'elixir-ls',
      '!expert',
      '!dexter',
      '!next-ls',
      '!lexical',
      '!emmet-language-server',
      '...',
    ],
  ),
  'Elm': LanguageSettings(formatOnSave: 'on', tabSize: 4),
  'Erlang': LanguageSettings(languageServers: ['erlang-ls', '!elp', '...']),
  'Git Commit': LanguageSettings(
    preferredLineLength: 72,
    softWrap: 'editor_width',
    allowRewrap: 'anywhere',
  ),
  'Go': LanguageSettings(
    formatOnSave: 'on',
    hardTabs: true,
    debuggers: ['Delve'],
    codeActionsOnFormat: {'source.organizeImports': true},
  ),
  'GraphQL': LanguageSettings(formatOnSave: 'on', prettier: {'allowed': true}),
  'HEEx': LanguageSettings(
    formatOnSave: 'on',
    languageServers: ['elixir-ls', '!expert', '!dexter', '!next-ls', '!lexical', '...'],
  ),
  'HTML': LanguageSettings(prettier: {'allowed': true}),
  'HTML+ERB': LanguageSettings(languageServers: ['herb', '!ruby-lsp', '...']),
  'Java': LanguageSettings(
    prettier: {
      'allowed': true,
      'plugins': ['prettier-plugin-java'],
    },
  ),
  'JavaScript': LanguageSettings(
    languageServers: ['!typescript-language-server', 'vtsls', '...'],
    prettier: {'allowed': true},
  ),
  'JSON': LanguageSettings(prettier: {'allowed': true}),
  'JSONC': LanguageSettings(prettier: {'allowed': true}),
  'JS+ERB': LanguageSettings(languageServers: ['!ruby-lsp', '...']),
  'Kotlin': LanguageSettings(
    formatOnSave: 'on',
    languageServers: ['!kotlin-language-server', 'kotlin-lsp', '...'],
  ),
  'LaTeX': LanguageSettings(
    languageServers: ['texlab', '...'],
    formatter: 'language_server',
    prettier: {
      'allowed': true,
      'plugins': ['prettier-plugin-latex'],
    },
  ),
  'Markdown': LanguageSettings(
    softWrap: 'editor_width',
    allowRewrap: 'anywhere',
    useOnTypeFormat: false,
    removeTrailingWhitespaceOnSave: false,
    prettier: {'allowed': true},
    completions: {'words': 'disabled'},
  ),
  'PHP': LanguageSettings(
    languageServers: ['phpactor', '!intelephense', '!phptools', '!phpantom', '...'],
    prettier: {
      'allowed': true,
      'plugins': ['@prettier/plugin-php'],
      'parser': 'php',
    },
  ),
  'Plain Text': LanguageSettings(
    softWrap: 'editor_width',
    allowRewrap: 'anywhere',
    completions: {'words': 'disabled'},
  ),
  'Proto': LanguageSettings(
    languageServers: ['buf', '!protols', '!protobuf-language-server', '...'],
  ),
  'Python': LanguageSettings(
    languageServers: ['basedpyright', 'ruff', '!ty', '!pyrefly', '!pyright', '!pylsp', '...'],
    debuggers: ['Debugpy'],
    formatter: {
      'language_server': {'name': 'ruff'},
    },
    codeActionsOnFormat: {'source.organizeImports.ruff': true},
  ),
  'Ruby': LanguageSettings(
    languageServers: [
      'solargraph',
      '!ruby-lsp',
      '!rubocop',
      '!sorbet',
      '!steep',
      '!kanayago',
      '!fuzzy-ruby-server',
      '...',
    ],
  ),
  'Rust': LanguageSettings(formatOnSave: 'on', debuggers: ['CodeLLDB']),
  'SCSS': LanguageSettings(prettier: {'allowed': true}),
  'Starlark': LanguageSettings(
    formatOnSave: 'on',
    languageServers: ['starpls', '!buck2-lsp', '!tilt', '...'],
  ),
  'Svelte': LanguageSettings(
    languageServers: ['svelte-language-server', '...'],
    prettier: {
      'allowed': true,
      'plugins': ['prettier-plugin-svelte'],
    },
  ),
  'TSX': LanguageSettings(
    languageServers: ['!typescript-language-server', 'vtsls', '...'],
    prettier: {'allowed': true},
  ),
  'Twig': LanguageSettings(prettier: {'allowed': true}),
  'TypeScript': LanguageSettings(
    languageServers: ['!typescript-language-server', 'vtsls', '...'],
    prettier: {'allowed': true},
  ),
  'Typst': LanguageSettings(allowRewrap: 'anywhere'),
  'SystemVerilog': LanguageSettings(
    useOnTypeFormat: false,
    languageServers: ['slang', '!verible', '!veridian', '!svls', '...'],
  ),
  'Vue.js': LanguageSettings(
    languageServers: ['vue-language-server', 'vtsls', '...'],
    prettier: {'allowed': true},
  ),
  'XML': LanguageSettings(
    prettier: {
      'allowed': true,
      'plugins': ['@prettier/plugin-xml'],
    },
  ),
  'YAML': LanguageSettings(prettier: {'allowed': true}),
  'YAML+ERB': LanguageSettings(languageServers: ['!ruby-lsp', '...']),
  'Zig': LanguageSettings(formatOnSave: 'on', languageServers: ['zls', '...']),
};

const Map<String, LanguageSettings> _defaultWindowsLanguages = {
  'PHP': LanguageSettings(
    languageServers: ['intelephense', '!phpactor', '!phptools', '!phpantom', '...'],
  ),
};

const Map<String, AgentProfile> _defaultAgentProfiles = {
  'write': AgentProfile(
    name: 'Write',
    enableAllContextServers: true,
    tools: {
      'apply_code_action': true,
      'ask_user': false,
      'copy_path': true,
      'create_directory': true,
      'create_thread': true,
      'delete_path': true,
      'diagnostics': true,
      'edit_file': true,
      'fetch': true,
      'find_path': true,
      'find_references': true,
      'get_code_actions': true,
      'go_to_definition': true,
      'grep': true,
      'list_agents_and_models': true,
      'list_directory': true,
      'move_path': true,
      'read_file': true,
      'rename_symbol': true,
      'search_web': true,
      'skill': true,
      'spawn_agent': true,
      'terminal': true,
      'write_file': true,
    },
  ),
  'ask': AgentProfile(
    name: 'Ask',
    tools: {
      'ask_user': false,
      'create_thread': true,
      'diagnostics': true,
      'fetch': true,
      'find_path': true,
      'find_references': true,
      'get_code_actions': true,
      'go_to_definition': true,
      'grep': true,
      'list_agents_and_models': true,
      'list_directory': true,
      'read_file': true,
      'search_web': true,
      'skill': true,
      'spawn_agent': true,
    },
  ),
  'minimal': AgentProfile(name: 'Minimal', enableAllContextServers: false, tools: {}),
};

const List<ExtensionCapability> _defaultExtensionCapabilities = [
  ExtensionCapability(kind: 'process:exec', command: '*', args: ['**']),
  ExtensionCapability(kind: 'download_file', host: '*', path: ['**']),
  ExtensionCapability(kind: 'npm:install', package: '*'),
];

const List<dynamic> _defaultPathHyperlinkRegexes = [
  'File "(?<path>[^"]+)", line (?<line>[0-9]+)',
  [
    '(?x)',
    '(?<path>',
    '    (',
    '        # multi-char path: first char (not opening delimiter, space, or box drawing char)',
    '        [^({\\[<"\'`\\ \\u2500-\\u257F]',
    '        # middle chars: non-space, and colon/paren only if not followed by digit/paren/space',
    '        ([^\\ :(]|[:(][^0-9()\\ ])*',
    '        # last char: not closing delimiter or colon',
    '        [^()}\\]>"\'`.,;:\\ ]',
    '    |',
    '        # single-char path: not delimiter, punctuation, space, or box drawing char',
    '        [^(){}\\[\\]<>"\'`.,;:\\ \\u2500-\\u257F]',
    '    )',
    '    # optional line/column suffix (included in path for PathWithPosition::parse_str)',
    '    (:+[0-9]+(:[0-9]+)?|:?\\([0-9]+([,:]?[0-9]+)?\\))?',
    ')',
  ],
];
