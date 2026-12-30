/// The Bull Bitcoin design-system component library.
///
/// Import this single barrel; it re-exports a curated `show` list of Flutter
/// layout/foundation primitives plus every `Bull*` component and the theme.
/// Internals live under `lib/src/`.
library;

export 'src/buttons/bull_copy_action.dart';
export 'src/buttons/bull_field_action.dart';
export 'src/inputs/bull_qr_viewfinder.dart'
    show
        BullQrViewfinder,
        QrViewfinderController,
        kQrAcquireDuration,
        kQrActionButtonSize,
        kQrActionStripPadding,
        kQrAssumedPreviewAspectRatio,
        kQrCropPercent,
        qrScanAreaForPreview;
export 'src/payments/bull_action_bar_surface.dart';
export 'src/animations/bull_payment_animation.dart';
export 'src/animations/bull_payment_progress.dart';
export 'src/animations/bull_payment_step_rail.dart';
export 'src/animations/bull_payment_transition.dart';
export 'src/animations/recoverbull/bull_recoverbull_connection.dart';
export 'src/animations/recoverbull/bull_recoverbull_vault.dart';

export 'package:flutter/services.dart'
    show SmartDashesType, SmartQuotesType, HapticFeedback;
export 'package:flutter/semantics.dart' show CustomSemanticsAction;

// Curated re-export of Flutter foundation/layout primitives (Decision D5).
// A blanket `export 'package:flutter/widgets.dart'` is deliberately avoided —
// the list grows on demand as components need more symbols.
export 'package:flutter/widgets.dart'
    show
        AbsorbPointer,
        Align,
        AppLifecycleListener,
        AppLifecycleState,
        Alignment,
        AlwaysScrollableScrollPhysics,
        AnimatedContainer,
        AnimatedPositioned,
        AnimatedSize,
        AspectRatio,
        Axis,
        Border,
        BorderRadius,
        BorderSide,
        BoxConstraints,
        BoxDecoration,
        BoxShape,
        BuildContext,
        Center,
        Color,
        Column,
        ConstrainedBox,
        Container,
        CrossAxisAlignment,
        Curves,
        DragTarget,
        DragTargetDetails,
        EdgeInsets,
        EdgeInsetsGeometry,
        Expanded,
        ExcludeSemantics,
        Semantics,
        Flexible,
        FontFeature,
        FontWeight,
        FractionallySizedBox,
        GestureDetector,
        GlobalKey,
        HitTestBehavior,
        IconData,
        IgnorePointer,
        IntrinsicHeight,
        Key,
        LayoutBuilder,
        Locale,
        Localizations,
        LocalizationsDelegate,
        ListView,
        LongPressDraggable,
        MainAxisAlignment,
        MainAxisSize,
        MediaQuery,
        MergeSemantics,
        Navigator,
        NeverScrollableScrollPhysics,
        Opacity,
        Overlay,
        OverlayState,
        Padding,
        PageController,
        PageScrollPhysics,
        PageView,
        PlaceholderAlignment,
        Positioned,
        PopScope,
        Radius,
        Row,
        SafeArea,
        ScrollController,
        SingleChildScrollView,
        SizedBox,
        Spacer,
        StackFit,
        Stack,
        State,
        StatefulWidget,
        StatelessWidget,
        Text,
        TextAlign,
        TextBaseline,
        TextDecoration,
        TextDecorationStyle,
        TextDirection,
        TextEditingController,
        TextOverflow,
        TextSpan,
        TextStyle,
        ValueChanged,
        ValueKey,
        VerticalDirection,
        VoidCallback,
        Widget,
        WidgetsBinding,
        WidgetsBindingObserver,
        WidgetSpan,
        Wrap,
        WrapCrossAlignment;

// Material/services symbols required by component public APIs.
export 'package:material_ui/material_ui.dart'
    show
        FormFieldValidator,
        MaterialPageRoute,
        RefreshCallback,
        RefreshIndicatorStatus,
        TextTheme;
export 'package:flutter/services.dart' show TextInputFormatter;
export 'package:flutter/widgets.dart' show FocusNode;

export 'src/layout/gap.dart' show Gap;

// Theme.
export 'src/theme/bull_header_style.dart';
export 'src/theme/bull_icon.dart';
export 'src/theme/bull_keypad_colors.dart';
export 'src/theme/bull_shapes.dart';
export 'src/theme/bull_theme.dart';
export 'src/theme/bull_tokens.dart';
export 'src/theme/payment_animation_palette.dart';
export 'src/theme/bull_glyph.dart';
export 'src/theme/bull_typography.dart';
export 'src/theme/bull_ui_extensions.dart';

// Chrome.
export 'src/chrome/bull_launch_shell.dart';
export 'src/chrome/bull_page_shell.dart';
export 'src/chrome/bull_scaffold.dart';
export 'src/chrome/bull_selection_action_bar.dart';
export 'src/chrome/bull_success_screen.dart';
export 'src/chrome/bull_top_bar.dart';

// Buttons.
export 'src/buttons/bull_advanced_options_link.dart'
    show BullAdvancedOptionsLink;
export 'src/buttons/bull_action_stack.dart';
export 'src/buttons/bull_button.dart';
export 'src/buttons/bull_flip_button.dart';
export 'src/buttons/bull_text_link.dart';
export 'src/buttons/bull_receive_send_buttons.dart';
export 'src/buttons/bull_inline_buttons.dart';
export 'src/buttons/bull_shortcut.dart';
export 'src/buttons/bull_viewer_action_button.dart';

// Inputs.
export 'src/inputs/bull_amount_input.dart';
export 'src/inputs/bull_amount_request_field.dart';
export 'src/inputs/bull_labels_field.dart';
export 'src/data_display/bull_dashed_outline.dart';
export 'src/inputs/bull_suggestion_chip.dart';
export 'src/inputs/bull_amount_input_value.dart';
export 'src/inputs/bull_amount_input_formatter.dart';
export 'src/inputs/bull_hero_amount_field.dart';
export 'src/inputs/bull_checkbox.dart';
export 'src/inputs/bull_copy_field.dart';
export 'src/inputs/bull_dropdown.dart';
export 'src/inputs/bull_dropdown_menu.dart' show showBullDropdownMenu;
export 'src/inputs/bull_choice_chip.dart';
export 'src/inputs/bull_filter_chip.dart';
export 'src/inputs/bull_input_text.dart';
export 'src/inputs/bull_payment_destination_input.dart';
export 'src/inputs/bull_keypad.dart' show BullKeyScramble;
export 'src/inputs/bull_picker_chip.dart';
export 'src/inputs/bull_picker_item.dart';
export 'src/inputs/bull_keyboard_actions.dart';
export 'src/inputs/bull_labeled_text_input.dart';
export 'src/inputs/bull_lowercase_input_formatter.dart';
export 'src/inputs/bull_mnemonic_keyboard.dart';
export 'src/inputs/bull_paste_input.dart';
export 'src/inputs/bull_search_bar.dart';
export 'src/inputs/bull_pin_dots.dart';
export 'src/inputs/bull_pin_pad.dart';
export 'src/inputs/bull_secret_text_input.dart';
export 'src/inputs/bull_text_form_field.dart';
export 'src/inputs/bull_selectable_list.dart';
export 'src/inputs/bull_seven_tap_action.dart';
export 'src/inputs/bull_transfer_pair_card.dart';

// Controls.
export 'src/controls/bull_segmented.dart';
export 'src/controls/bull_tabs.dart';
export 'src/controls/bull_switch.dart';

// Feedback.
export 'src/feedback/bull_screen_privacy_gate.dart';
export 'src/feedback/bull_countdown.dart';
export 'src/feedback/bull_error_state.dart';
export 'src/feedback/bull_async_status.dart';
export 'src/feedback/bull_fading_linear_progress.dart';
export 'src/feedback/bull_refresh_body.dart' show BullRefreshBody;
export 'src/feedback/bull_refresh_cubes.dart' show BullRefreshCubes;
export 'src/feedback/bull_refresh_indicator.dart'
    show BullPullableBody, BullRefreshIndicator, BullRefreshIndicatorState;
export 'src/feedback/nfc_polling_animation.dart';
export 'src/feedback/bull_shimmer.dart';
export 'src/feedback/bull_success_animation.dart';
export 'src/feedback/bull_notice.dart';
export 'src/feedback/bull_snack_bar.dart';
export 'src/feedback/bull_transaction_skeleton.dart';

// Layout.
export 'src/layout/bull_carousel.dart';
export 'src/layout/bull_after_route_transition.dart';
export 'src/layout/bull_stream_value_builder.dart';
export 'src/layout/bull_header_background.dart';
export 'src/layout/bull_pattern_background.dart';
export 'src/layout/bull_scrollable_column.dart';
export 'src/layout/bull_stacked_page.dart';

// Data display.
export 'src/data_display/bull_alert_card.dart';
export 'src/data_display/bull_amount.dart';
export 'src/data_display/bull_amount_scope.dart';
export 'src/data_display/bull_fiat_equivalent.dart';
export 'generated/l10n/bull_ui_localizations.dart';
export 'src/data_display/bull_address_text.dart';
export 'src/data_display/bull_address_grid.dart';
export 'src/data_display/bull_summary_row.dart';
export 'src/data_display/bull_backup_option_card.dart';
export 'src/data_display/bull_brand_assets.dart';
export 'src/data_display/bull_badge.dart';
export 'src/data_display/bull_network_badge.dart';
export 'src/data_display/bull_wallet_badge.dart';
export 'src/data_display/bull_bordered_tile.dart';
export 'src/data_display/bull_date_locale.dart';
export 'src/data_display/bull_details_table.dart';
export 'src/data_display/bull_payment_confirmation.dart';
export 'src/data_display/bull_info_bar.dart';
export 'src/data_display/bull_info_card.dart';
export 'src/data_display/bull_home_notice.dart';
export 'src/data_display/bull_label_chip.dart';
export 'src/data_display/bull_note_row.dart';
export 'src/data_display/bull_icon_box.dart';
export 'src/feedback/bull_guidance_block.dart';
export 'src/data_display/bull_list_group.dart';
export 'src/data_display/bull_status_dot.dart';
export 'src/data_display/bull_steps.dart';
export 'src/data_display/bull_success_icon.dart';
export 'src/data_display/bull_options_tag.dart';
export 'src/data_display/bull_qr_code.dart';
export 'src/data_display/bull_section_header.dart';
export 'src/data_display/bull_amount_hero.dart';
export 'src/data_display/bull_copy_value.dart';
export 'src/data_display/bull_status_block.dart';
export 'src/data_display/bull_transaction_format.dart';
export 'src/data_display/bull_settings_entry_item.dart';
export 'src/data_display/bull_settings_entry_tile.dart';
export 'src/data_display/bull_server_tile.dart';
export 'src/data_display/bull_stat_tile.dart';
export 'src/data_display/bull_invoice_viewer.dart';
export 'src/data_display/bull_transaction_viewer.dart';
export 'src/data_display/bull_text.dart';
export 'src/data_display/bull_time_ago.dart';
export 'src/data_display/bull_transactions_by_day_list.dart';

// Support.
export 'src/support/bull_support_button.dart';
export 'src/support/bull_support_scope.dart';

// Overlays.
export 'src/overlays/bull_bottom_sheet.dart';
export 'src/overlays/bull_filter_sheet.dart';
export 'src/overlays/bull_confirm_dialog.dart';
export 'src/overlays/bull_confirm_sheet.dart';
export 'src/overlays/bull_dialog.dart';
export 'src/overlays/bull_disclosure_sheet.dart';
export 'src/overlays/bull_fee_sheet.dart';
export 'src/overlays/bull_identifier_sheet.dart';
export 'src/overlays/bull_identifier_share.dart';
export 'src/data_display/copy_with_feedback.dart' show copyWithFeedback;
export 'src/overlays/bull_instructions_sheet.dart';
export 'src/overlays/bull_note_sheet.dart';
export 'src/overlays/bull_labels_sheet.dart';
export 'src/overlays/bull_picker_sheet.dart';
export 'src/overlays/bull_sheet_content.dart';

export 'src/localization/bull_ui_localizations_delegate.dart';

export 'src/layout/home_hero_backdrop.dart' show HomeHeroBackdrop;
export 'src/inputs/qr_scanner_surface.dart' show QrScannerSurface;
export 'src/layout/settings_list_page.dart'
    show
        SettingsExperimentalFeatureRow,
        SettingsInlineLabel,
        SettingsListGroup,
        SettingsListPage,
        SettingsListRow,
        SettingsListSection,
        SettingsNamedControl,
        SettingsPageBar,
        SettingsPickerControl,
        SettingsSegmentedRow,
        SettingsSwitchControl,
        showSettingsPickerSheet;
export 'src/feedback/bull_refresh_indicator.dart' show BullRefreshLineAnchor;
export 'src/feedback/bull_refresh_scope.dart' show BullRefreshScope;
export 'src/inputs/picker_choice.dart' show PickerChoice;
