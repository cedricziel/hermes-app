import 'artifact_use_cases.dart';
import 'conversation_find_use_cases.dart';
import 'files_use_cases.dart';
import 'markdown_use_cases.dart';
import 'desktop_menu_bar_use_cases.dart';
import 'keyboard_shortcuts_use_cases.dart';
import 'command_palette_use_cases.dart';
import 'focus_ring_use_cases.dart';
import 'server_care_logs_use_cases.dart';
import 'workspaces_use_cases.dart';
import 'tools_use_cases.dart';
import 'voice_call_use_cases.dart';
import 'messenger_identity_use_cases.dart';
import 'reaction_use_cases.dart';
import 'billing_verification_use_cases.dart';
import 'change_invalidation_use_cases.dart';
import 'memory_proposal_use_cases.dart';
import 'memory_tool_use_cases.dart';
import 'memory_use_cases.dart';
import 'session_usage_use_cases.dart';
import 'code_tool_body_use_cases.dart';
import 'tool_rows_table_use_cases.dart';
import 'link_preview_use_cases.dart';
import 'sources_row_use_cases.dart';
import 'tool_image_gallery_use_cases.dart';
import 'tool_value_use_cases.dart';
import 'mcp_content_use_cases.dart';
import 'connector_operation_use_cases.dart';
import 'side_result_use_cases.dart';
import 'process_output_use_cases.dart';
import 'agent_row_use_cases.dart';
import 'agent_output_use_cases.dart';
import 'agent_note_use_cases.dart';
import 'agent_detail_use_cases.dart';
import 'agent_confirm_use_cases.dart';
import 'subagent_card_use_cases.dart';
import 'agent_warning_use_cases.dart';
import 'session_state_use_cases.dart';
import 'todo_plan_use_cases.dart';
import 'activity_panel_use_cases.dart';
import 'needs_you_dock_use_cases.dart';
import 'activity_line_use_cases.dart';
import 'moa_progress_use_cases.dart';
import 'background_check_status_use_cases.dart';
import 'open_settings_button_use_cases.dart';
import 'queue_recovery_use_cases.dart';
import 'chat_checkpoints_use_cases.dart';
import 'chat_checkpoint_restore_use_cases.dart';
import 'chat_context_use_cases.dart';
import 'chat_data_part_use_cases.dart';
import 'chat_send_hold_use_cases.dart';
import 'transcript_outcome_line_use_cases.dart';
import 'reply_interrupted_use_cases.dart';
import 'reply_reconnecting_use_cases.dart';
import 'chat_suggestions_use_cases.dart';
import 'chat_prompt_library_use_cases.dart';
import 'connection_use_cases.dart';
import 'thread_grouping_use_cases.dart';
import 'new_chat_fab_use_cases.dart';
import 'session_export_use_cases.dart';
import 'chat_branch_use_cases.dart';
import 'chat_renderer_use_cases.dart';

import 'package:widgetbook/widgetbook.dart';

import 'grouped_dialog_use_cases.dart';
import 'grouped_form_use_cases.dart';
import 'grouped_row_value_width_use_cases.dart';
import 'handoff_use_cases.dart';
import 'adaptive_use_cases.dart';
import 'adaptive_chrome_use_cases.dart';
import 'app_icons_use_cases.dart';
import 'app_use_cases.dart';
import 'chat_thread_use_cases.dart';
import 'chat_use_cases.dart';
import 'conversation_window_use_cases.dart';
import 'dialogs_use_cases.dart';
import 'kanban_use_cases.dart';
import 'kanban_form_use_cases.dart';
import 'kanban_dialog_use_cases.dart';
import 'thread_rename_plugin_env_dialog_use_cases.dart';
import 'mac_sidebar_use_cases.dart';
import 'mac_toolbar_use_cases.dart';
import 'mcp_screen_use_cases.dart';
import 'mcp_use_cases.dart';
import 'provider_setup_use_cases.dart';
import 'secret_field_use_cases.dart';
import 'shared_widgets_use_cases.dart';
import 'app_badge_use_cases.dart';
import 'app_banner_use_cases.dart';
import 'model_use_cases.dart';
import 'palette_use_cases.dart';
import 'platform_hint_use_cases.dart';
import 'plugins_screen_use_cases.dart';
import 'plugins_use_cases.dart';
import 'quick_look_use_cases.dart';
import 'quick_panel_use_cases.dart';
import 'schedules_mac_use_cases.dart';
import 'schedules_screen_use_cases.dart';
import 'settings_chrome_use_cases.dart';
import 'settings_screen_use_cases.dart';
import 'messaging_use_cases.dart';
import 'skills_messaging_use_cases.dart';
import 'skills_curator_use_cases.dart';
import 'skills_use_cases.dart';
import 'state_message_use_cases.dart';
import 'bot_screen_header_use_cases.dart';
import 'bot_screen_use_cases.dart';
import 'soul_use_cases.dart';
import 'whatsapp_use_cases.dart';
import 'busy_bar_use_cases.dart';
import 'menu_bar_extra_use_cases.dart';
import 'spotlight_use_cases.dart';
import 'bot_mode_roster_use_cases.dart';
import 'bot_chat_use_cases.dart';
import 'group_use_cases.dart';
import 'state_use_cases.dart';
import 'schedules_use_cases.dart';
import 'sudo_password_use_cases.dart';
import 'voice_use_cases.dart';
import 'grouped_row_use_cases.dart';
import 'server_care_check_use_cases.dart';
import 'server_care_gateway_use_cases.dart';
import 'server_care_split_use_cases.dart';
import 'server_care_status_use_cases.dart';
import 'server_care_update_logs_use_cases.dart';
import 'server_care_update_run_use_cases.dart';
import 'server_care_usage_use_cases.dart';

final List<WidgetbookNode> directories = [
  filesNode(),
  workspacesNode(),
  voiceCallNode(),
  messengerIdentityNode(),
  reactionNode(),
  changeInvalidationNode(),
  agentWarningNode(),
  sessionStateNode(),
  todoPlanNode(),
  activityPanelNode(),
  botScreenNode(),
  sudoPasswordPromptNode(),
  botScreenViewerNode(),
  botScreenViewerHeaderNode(),
  activityButtonNode(),
  activityLineNode(),
  macToolbarSubtitleNode(),
  needsYouDockNode(),
  needsYouBodiesNode(),
  activityWaitingMarkerNode(),
  moaProgressNode(),
  backgroundCheckStatusNode(),
  openSettingsButtonNode(),
  queueRecoveryNode(),
  connectionNode(),
  handoffNode(),
  paletteNode(),
  stateMessageNode(),
  busyBarNode(),
  groupedRowValueNode(),
  focusRingNode(),
  keyboardShortcutsNode(),
  commandPaletteNode(),
  desktopMenuBarNode(),
  ...serverCareStatusNodes(),
  ...serverCareSplitNodes(),
  ...serverCareGatewayNodes(),
  ...serverCareUpdateLogsNodes(),
  ...serverCareLogsNodes(),
  ...serverCareCheckNodes(),
  ...serverCareUpdateRunNodes(),
  ...serverCareUsageNodes(),
  platformHintNode(),
  adaptiveChromeNode(),
  settingsChromeNode(),
  groupedFormNode(),
  groupedRowValueWidthNode(),
  groupedDialogNode(),
  macToolbarNode(),
  menuBarExtraNode(),
  spotlightNode(),
  appIconsNode(),
  appNode(),
  adaptiveNode(),
  dialogsNode(),
  chatNode(),
  memoryNode(),
  memoryProposalsNode(),
  memoryToolNode(),
  sessionUsageNode(),
  codeToolBodyNode(),
  toolRowsTableNode(),
  linkPreviewNode(),
  sourcesRowNode(),
  toolImageGalleryNode(),
  toolValueNode(),
  chatContextNode(),
  chatDataPartsNode(),
  mcpContentNode(),
  chatCheckpointsNode(),
  chatCheckpointRestoreNode(),
  transcriptOutcomeLineNode(),
  replyReconnectingNode(),
  replyInterruptedNode(),
  chatSendHoldNode(),
  connectorOperationNode(),
  sideResultNode(),
  processOutputNode(),
  agentRowNode(),
  agentOutputNode(),
  agentNoteNode(),
  agentDetailNode(),
  agentConfirmNode(),
  subagentCardNode(),
  billingVerificationNode(),
  chatSuggestionsNode(),
  chatPromptLibraryNode(),
  chatBranchNode(),
  chatRendererNode(),
  chatThreadNode(),
  conversationFindNode(),
  quickLookNode(),
  voiceNode(),
  macSidebarNode(),
  threadGroupingNode(),
  newChatFabNode(),
  sessionExportAlertNode(),
  conversationWindowNode(),
  quickPanelNode(),
  modelNode(),
  kanbanNode(),
  kanbanFormFieldsNode(),
  kanbanDialogsNode(),
  threadRenamePluginEnvDialogsNode(),
  schedulesNode(),
  schedulesScreensNode(),
  schedulesMacNode(),
  skillsMessagingNode(),
  skillsNode(),
  skillsCuratorNode(),
  messagingNode(),
  botModeRosterNode(),
  botChatNode(),
  groupUiNode(),
  statesNode(),
  pluginsNode(),
  pluginsScreensNode(),
  appBannerNode(),
  appBadgeNode(),
  secretFieldNode(),
  providerSetupNode(),
  sharedWidgetsNode(),
  mcpNode(),
  mcpScreensNode(),
  settingsScreensNode(),
  toolsNode(),
  soulNode(),
  whatsappNode(),
  markdownNode(),
  artifactNode(),
];
