import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:label_editor/label_editor.dart' show LabelEditor;
import 'package:material_ui/material_ui.dart';

import '../presentation/bloc/send_cubit.dart';
import 'send_note_input.dart';

final class SendNoteField extends StatelessWidget {
  const SendNoteField({super.key, this.enabled = true});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SendCubit>();
    final (label, draft) = context.select(
      (SendCubit cubit) => (cubit.state.label, cubit.state.noteDraft),
    );
    return SendNoteInput(
      enabled: enabled,
      value: draft ?? label,
      error: draft == null ? null : LabelEditor.validateNote(context, draft),
      onChanged: cubit.noteChanged,
      onFinished: cubit.noteEditingFinished,
      loadSuggestions: cubit.fetchDistinctLabels,
    );
  }
}
