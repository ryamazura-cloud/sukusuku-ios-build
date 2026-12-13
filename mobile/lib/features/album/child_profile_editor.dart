import 'package:flutter/material.dart';

import 'album_api.dart';
import 'album_widgets.dart';

class ChildProfileEditor extends StatefulWidget {
  const ChildProfileEditor({super.key, this.child});

  final AlbumRow? child;

  @override
  State<ChildProfileEditor> createState() => _ChildProfileEditorState();
}

class _ChildProfileEditorState extends State<ChildProfileEditor> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(
    text: widget.child?['name'] as String?,
  );
  late final height = TextEditingController(
    text: widget.child?['birthHeightCm']?.toString(),
  );
  late final weight = TextEditingController(
    text: widget.child?['birthWeightGrams']?.toString(),
  );
  late DateTime? birthday = DateTime.tryParse(
    widget.child?['birthday'] as String? ?? '',
  );
  late TimeOfDay? birthTime = _parseTime(widget.child?['birthTime']);
  late String bloodType = widget.child?['bloodType'] as String? ?? '';

  static TimeOfDay? _parseTime(Object? value) {
    if (value is! String ||
        !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(value)) {
      return null;
    }
    return TimeOfDay(
      hour: int.parse(value.substring(0, 2)),
      minute: int.parse(value.substring(3)),
    );
  }

  static String _formatTime(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  void save() {
    if (form.currentState?.validate() != true) return;
    final time = birthTime;
    Navigator.pop(context, <String, Object?>{
      'name': name.text.trim(),
      'birthday': dateLabel(birthday!),
      'birthTime': time == null ? null : _formatTime(time),
      'birthHeightCm': double.tryParse(height.text.trim()),
      'birthWeightGrams': int.tryParse(weight.text.trim()),
      'bloodType': bloodType.isEmpty ? null : bloodType,
    });
  }

  @override
  void dispose() {
    name.dispose();
    height.dispose();
    weight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.child == null ? '子どもを登録' : '子どものプロフィールを編集'),
    scrollable: true,
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: name,
            decoration: const InputDecoration(labelText: '名前・ニックネーム'),
            maxLength: 60,
            validator: (value) =>
                value == null || value.trim().isEmpty ? '名前を入力してください' : null,
          ),
          FormField<DateTime>(
            initialValue: birthday,
            validator: (value) => value == null ? '生年月日を選択してください' : null,
            builder: (field) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(
                    birthday == null
                        ? '生年月日を選択'
                        : '生年月日  ${dateLabel(birthday!)}',
                  ),
                  onPressed: () async {
                    final selected = await showDatePicker(
                      context: context,
                      helpText: '生年月日を選択',
                      initialDate: birthday ?? DateTime.now(),
                      firstDate: DateTime(1900),
                      lastDate: DateTime(9999, 12, 31),
                    );
                    if (!mounted || selected == null) return;
                    setState(() => birthday = selected);
                    field.didChange(selected);
                  },
                ),
                if (field.errorText case final error?)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.schedule),
                  label: Text(switch (birthTime) {
                    final time? => '出生時刻  ${_formatTime(time)}',
                    null => '出生時刻（任意）',
                  }),
                  onPressed: () async {
                    final selected = await showTimePicker(
                      context: context,
                      helpText: '出生時刻を選択',
                      initialTime:
                          birthTime ?? const TimeOfDay(hour: 0, minute: 0),
                      builder: (context, child) => MediaQuery(
                        data: MediaQuery.of(context)
                            .copyWith(alwaysUse24HourFormat: true),
                        child: child!,
                      ),
                    );
                    if (mounted && selected != null)
                      setState(() => birthTime = selected);
                  },
                ),
              ),
              if (birthTime != null)
                IconButton(
                  tooltip: '出生時刻をクリア',
                  onPressed: () => setState(() => birthTime = null),
                  icon: const Icon(Icons.clear),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: height,
            decoration: const InputDecoration(
              labelText: '出生時の身長（任意）',
              suffixText: 'cm',
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty) return null;
              final number = double.tryParse(text);
              return number != null && number.isFinite && number > 0
                  ? null
                  : '身長を正の数で入力してください';
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: weight,
            decoration: const InputDecoration(
              labelText: '出生時の体重（任意）',
              suffixText: 'g',
            ),
            keyboardType: TextInputType.number,
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty) return null;
              final number = int.tryParse(text, radix: 10);
              return number != null && number > 0 && number <= 9007199254740991
                  ? null
                  : '体重をグラム単位の整数で入力してください';
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: bloodType,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '血液型（任意）'),
            items: const [
              DropdownMenuItem(value: '', child: Text('未設定')),
              DropdownMenuItem(value: 'A', child: Text('A型')),
              DropdownMenuItem(value: 'B', child: Text('B型')),
              DropdownMenuItem(value: 'O', child: Text('O型')),
              DropdownMenuItem(value: 'AB', child: Text('AB型')),
            ],
            onChanged: (value) => bloodType = value ?? '',
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('キャンセル'),
      ),
      FilledButton(onPressed: save, child: const Text('保存')),
    ],
  );
}
