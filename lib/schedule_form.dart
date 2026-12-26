import 'package:flutter/cupertino.dart'
    show
        CupertinoDatePicker,
        CupertinoDatePickerMode,
        CupertinoPicker,
        FixedExtentScrollController;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'domain.dart';
import 'ui_common.dart';

const treatmentMinuteChoices = [15, 20, 30, 40, 45, 60, 75, 90, 120, 150, 180];

int nearestTreatmentMinutes(int minutes) {
  var best = treatmentMinuteChoices.first;
  var gap = (minutes - best).abs();
  for (final choice in treatmentMinuteChoices) {
    final next = (minutes - choice).abs();
    if (next < gap) {
      best = choice;
      gap = next;
    }
  }
  return best;
}

String _stripSession(String title) =>
    title.replaceFirst(RegExp(r'（第\d+次）$'), '').trim();

List<MedDose> _medsFromTitle(String title) {
  if (title.isEmpty || title == '吃药' || title == '用药') {
    return const [MedDose('')];
  }
  final body = title.endsWith('等')
      ? title.substring(0, title.length - 1)
      : title;
  if (!body.contains('、')) return [MedDose(title)];
  final parts = [
    for (final part in body.split('、'))
      if (part.trim().isNotEmpty) MedDose(part.trim()),
  ];
  return parts.isEmpty ? const [MedDose('')] : parts;
}

/// 点选某一天就用，不再放确认和取消。只改年份时先留在日历上，方便接着选日子。
Future<DateTime?> showScheduleDatePicker(
  BuildContext context,
  DateTime initial,
) {
  final first = DateTime(2000);
  final last = DateTime(2100, 12, 31);
  var selected = DateTime(initial.year, initial.month, initial.day);
  if (selected.isBefore(first)) selected = first;
  if (selected.isAfter(last)) selected = last;
  var closed = false;
  return showDialog<DateTime>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: pageBg,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: RepaintBoundary(
        key: const Key('schedule_date_dialog'),
        child: ColoredBox(
          color: pageBg,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
            child: CalendarDatePicker(
              initialDate: selected,
              firstDate: first,
              lastDate: last,
              onDateChanged: (picked) {
                final previous = selected;
                selected = picked;
                final onlyYear =
                    picked.year != previous.year &&
                    picked.month == previous.month &&
                    picked.day == previous.day;
                if (onlyYear || closed) return;
                closed = true;
                // 日历在 setState 里回调。等这一帧结束再关，避免关不掉。
                final navigator = Navigator.of(dialogContext);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  navigator.pop(picked);
                });
              },
            ),
          ),
        ),
      ),
    ),
  ).then((picked) => picked ?? selected);
}

/// 像时钟闹钟那样上下拨时间。松手离开即用，没有确认和取消。
Future<String> showScheduleTimePicker(BuildContext context, String initial) {
  final clock = normalizeClock(initial);
  final parts = clock.split(':');
  var hour = int.parse(parts[0]);
  var minute = int.parse(parts[1]);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: pageBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => _PickerSheet(
      boundaryKey: const Key('schedule_time_sheet'),
      child: CupertinoDatePicker(
        mode: CupertinoDatePickerMode.time,
        use24hFormat: true,
        initialDateTime: DateTime(2020, 1, 1, hour, minute),
        onDateTimeChanged: (value) {
          hour = value.hour;
          minute = value.minute;
        },
      ),
    ),
  ).then(
    (_) =>
        '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}',
  );
}

Future<int> showScheduleDurationPicker(BuildContext context, int initial) {
  var selected = nearestTreatmentMinutes(initial);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: pageBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => _DurationWheel(
      initial: selected,
      onChanged: (value) => selected = value,
    ),
  ).then((_) => selected);
}

class _DurationWheel extends StatefulWidget {
  const _DurationWheel({required this.initial, required this.onChanged});
  final int initial;
  final ValueChanged<int> onChanged;

  @override
  State<_DurationWheel> createState() => _DurationWheelState();
}

class _DurationWheelState extends State<_DurationWheel> {
  late final FixedExtentScrollController controller =
      FixedExtentScrollController(
        initialItem: treatmentMinuteChoices.indexOf(widget.initial),
      );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _PickerSheet(
      child: CupertinoPicker(
        scrollController: controller,
        itemExtent: 40,
        onSelectedItemChanged: (index) =>
            widget.onChanged(treatmentMinuteChoices[index]),
        children: [
          for (final minutes in treatmentMinuteChoices)
            Center(
              child: Text(
                durationLabel(minutes),
                style: const TextStyle(fontSize: 22, color: ink),
              ),
            ),
        ],
      ),
    );
  }
}

int _clamp(int value, int min, int max) {
  if (value < min) return min;
  if (value > max) return max;
  return value;
}

class _PickerSheet extends StatelessWidget {
  const _PickerSheet({required this.child, this.boundaryKey});
  final Widget child;
  final Key? boundaryKey;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      key: boundaryKey,
      child: ColoredBox(
        color: pageBg,
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 280,
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: line,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Expanded(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MedField {
  _MedField(MedDose med)
    : name = TextEditingController(text: med.name),
      dose = TextEditingController(text: med.dose),
      count = TextEditingController(
        text: med.count == null ? '' : '${med.count}',
      );
  final TextEditingController name;
  final TextEditingController dose;
  final TextEditingController count;

  void dispose() {
    name.dispose();
    dose.dispose();
    count.dispose();
  }
}

class _SlotEditor {
  _SlotEditor(this.time, List<MedDose> meds)
    : meds = [
        for (final med in (meds.isEmpty ? const [MedDose('')] : meds))
          _MedField(med),
      ];
  String time;
  final List<_MedField> meds;

  void dispose() {
    for (final med in meds) {
      med.dispose();
    }
  }
}

/// 加日程的表单。类型不同，下面的字段也不同。
class ScheduleEditorBody extends StatefulWidget {
  const ScheduleEditorBody({
    super.key,
    this.initial,
    this.editing = false,
    this.templates = const [],
    required this.onSave,
    this.onDelete,
    this.onTemplates,
  });

  final Json? initial;
  final bool editing;
  final List<ScheduleTemplate> templates;
  final Future<void> Function(ScheduleInput input) onSave;
  final Future<void> Function()? onDelete;
  final Future<void> Function(List<ScheduleTemplate> templates)? onTemplates;

  @override
  State<ScheduleEditorBody> createState() => _ScheduleEditorBodyState();
}

class _ScheduleEditorBodyState extends State<ScheduleEditorBody> {
  final remark = TextEditingController();
  final name = TextEditingController();
  final place = TextEditingController();
  final observation = TextEditingController();
  final templateName = TextEditingController();
  final everyCtrl = FixedExtentScrollController(initialItem: 6);
  final countCtrl = FixedExtentScrollController(initialItem: 7);

  late String type = '就诊';
  late String date = day(DateTime.now().add(const Duration(days: 1)));
  var time = '09:00';
  var minutes = 30;
  var repeat = false;
  var everyDays = 7;
  var count = 8;
  var repeatTuned = false;
  var syncingWheels = false;
  var namingTemplate = false;
  var busy = false;
  var slotEditors = <_SlotEditor>[];
  late List<ScheduleTemplate> templates = [...widget.templates];

  @override
  void initState() {
    super.initState();
    _read(widget.initial ?? const {});
  }

  @override
  void didUpdateWidget(covariant ScheduleEditorBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.templates != oldWidget.templates) {
      templates = [...widget.templates];
    }
  }

  void _read(Json data) {
    final stored = '${data['type'] ?? ''}'.trim();
    type = scheduleTypeOf(stored.isEmpty ? '就诊' : stored);
    final parsedDate = '${data['date'] ?? ''}'.trim();
    final fromNote = data['from_note'] == true;
    date = DateTime.tryParse(parsedDate) == null
        ? (fromNote ? '' : day(DateTime.now().add(const Duration(days: 1))))
        : parsedDate;
    time = fromNote && '${data['time'] ?? ''}'.trim().isEmpty
        ? ''
        : normalizeClock('${data['time'] ?? ''}');
    if (!widget.editing &&
        !fromNote &&
        data['time'] == null &&
        date == newDay()) {
      final now = DateTime.now();
      if (now.hour >= 9 && now.hour < 23) {
        time = normalizeClock('${now.hour + 1}:00');
      }
      if (now.hour == 23) time = '23:59';
    }
    place.text = '${data['place'] ?? ''}'.trim();
    final title = _stripSession('${data['title'] ?? ''}');
    final note = '${data['note'] ?? ''}'.trim();
    remark.text = switch (type) {
      '检查' => title == '检查' ? '' : title,
      '用药' || '其他' || '就诊' => note,
      _ => '',
    };
    if (type == '就诊' || type == '治疗')
      name.text = title == type || title == '\u590d\u5065' ? '' : title;
    if (type == '其他') name.text = title == '其他' ? '' : title;
    if (type == '治疗') {
      observation.text = note;
      final storedMinutes = data['minutes'] is num
          ? (data['minutes'] as num).toInt()
          : int.tryParse('${data['minutes'] ?? ''}');
      minutes = nearestTreatmentMinutes(storedMinutes ?? 30);
    }
    final slots = medSlotsOf(data['slots']);
    if (slots.isNotEmpty) {
      slotEditors = [
        for (final slot in slots) _SlotEditor(slot.time, slot.meds),
      ];
    } else if (type == '用药') {
      slotEditors = [_SlotEditor(time, _medsFromTitle(title))];
    } else {
      slotEditors = [
        _SlotEditor('08:00', const [MedDose('')]),
      ];
    }
  }

  @override
  void dispose() {
    for (final controller in [remark, name, place, observation, templateName]) {
      controller.dispose();
    }
    for (final slot in slotEditors) {
      slot.dispose();
    }
    everyCtrl.dispose();
    countCtrl.dispose();
    super.dispose();
  }

  void _setType(String next) {
    setState(() {
      type = next;
      if (next == '治疗') minutes = nearestTreatmentMinutes(minutes);
      if (next == '用药' && slotEditors.isEmpty) {
        slotEditors = [
          _SlotEditor('08:00', const [MedDose('')]),
        ];
      }
    });
  }

  void _jumpWheels() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (everyCtrl.hasClients) {
        everyCtrl.jumpToItem(_clamp(everyDays - 1, 0, 59));
      }
      if (countCtrl.hasClients) {
        countCtrl.jumpToItem(_clamp(count - 1, 0, 23));
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) syncingWheels = false;
      });
    });
  }

  void _setRepeat(bool value) {
    if (value && !repeatTuned) {
      switch (type) {
        case '用药':
          everyDays = 1;
          count = 7;
        case '治疗':
          everyDays = 1;
          count = 10;
        case '检查':
          everyDays = 7;
          count = 4;
        default:
          everyDays = 7;
          count = 8;
      }
    }
    if (value) syncingWheels = true;
    setState(() => repeat = value);
    if (value) _jumpWheels();
  }

  ScheduleInput _input() => ScheduleInput(
    type: type,
    date: date,
    time: time,
    remark: remark.text,
    name: name.text,
    place: place.text,
    observation: observation.text,
    minutes: type == '治疗' ? minutes : 0,
    slots: [
      for (final slot in slotEditors)
        MedSlot(slot.time, [
          for (final med in slot.meds)
            MedDose(
              med.name.text,
              dose: med.dose.text,
              count: tabletCountOf(med.count.text),
            ),
        ]),
    ],
    repeat: !widget.editing && repeat,
    everyDays: everyDays,
    count: count,
  );

  Future<void> _save() async {
    if (busy) return;
    final input = _input();
    final error = scheduleError(input);
    if (error != null) {
      message(context, error);
      return;
    }
    setState(() => busy = true);
    try {
      await widget.onSave(input);
    } on ArgumentError {
      if (mounted) message(context, '请填好间隔天数（大于 0）和次数（1 到 24）');
    } catch (error) {
      if (mounted) message(context, humanError(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _pickDate() async {
    final current = DateTime.tryParse(date) ?? DateTime.now();
    final picked = await showScheduleDatePicker(context, current);
    if (picked != null && mounted) setState(() => date = day(picked));
  }

  Future<void> _pickTime() async {
    final picked = await showScheduleTimePicker(context, time);
    if (mounted) setState(() => time = picked);
  }

  Future<void> _pickSlotTime(int index) async {
    final picked = await showScheduleTimePicker(
      context,
      slotEditors[index].time,
    );
    if (!mounted) return;
    setState(() {
      slotEditors[index].time = picked;
      slotEditors.sort((a, b) => a.time.compareTo(b.time));
    });
  }

  Future<void> _pickDuration() async {
    final picked = await showScheduleDurationPicker(context, minutes);
    if (mounted) setState(() => minutes = picked);
  }

  void _addSlot() {
    const prefs = ['08:00', '20:00', '12:00', '18:00', '07:30', '22:00'];
    final used = slotEditors.map((slot) => slot.time).toSet();
    var next = '15:00';
    for (final item in prefs) {
      if (!used.contains(item)) {
        next = item;
        break;
      }
    }
    setState(() => slotEditors.add(_SlotEditor(next, const [MedDose('')])));
  }

  void _removeSlot(int index) {
    if (slotEditors.length <= 1) return;
    final removed = slotEditors.removeAt(index);
    removed.dispose();
    setState(() {});
  }

  void _addMed(int index) {
    setState(() => slotEditors[index].meds.add(_MedField(const MedDose(''))));
  }

  void _removeMed(int slotIndex, int medIndex) {
    final meds = slotEditors[slotIndex].meds;
    if (meds.length <= 1) {
      meds.first.name.clear();
      meds.first.dose.clear();
      meds.first.count.clear();
      setState(() {});
      return;
    }
    meds.removeAt(medIndex).dispose();
    setState(() {});
  }

  /// 同一种药换到另一个时间时，剂量跟过去，片数仍按这一次填。
  void _shareDose(int slotIndex, int medIndex) {
    final field = slotEditors[slotIndex].meds[medIndex];
    final name = field.name.text.trim();
    if (name.isEmpty || field.dose.text.trim().isNotEmpty) return;
    for (final slot in slotEditors) {
      for (final other in slot.meds) {
        if (identical(other, field)) continue;
        if (other.name.text.trim() == name &&
            other.dose.text.trim().isNotEmpty) {
          field.dose.text = other.dose.text.trim();
          return;
        }
      }
    }
  }

  void _applyTemplate(ScheduleTemplate template) {
    name.text = template.title.trim().isEmpty ? template.name : template.title;
    place.text = template.place;
    remark.text = template.note;
    time = normalizeClock(template.time);
    if (!widget.editing) {
      repeat = template.repeat;
      everyDays = _clamp(template.everyDays, 1, 60);
      count = _clamp(template.count, 1, 24);
      repeatTuned = true;
      if (repeat) syncingWheels = true;
    }
    setState(() {});
    if (repeat && !widget.editing) _jumpWheels();
  }

  Future<void> _deleteTemplate(ScheduleTemplate template) async {
    final next = [
      for (final item in templates)
        if (item.id != template.id) item,
    ];
    setState(() => templates = next);
    try {
      await widget.onTemplates?.call(next);
    } catch (_) {
      if (mounted) message(context, '模板暂时没能去掉');
    }
  }

  void _startNaming() {
    if (name.text.trim().isEmpty &&
        place.text.trim().isEmpty &&
        remark.text.trim().isEmpty) {
      message(context, '先写上名称，再存成模板');
      return;
    }
    templateName.text = name.text.trim();
    setState(() => namingTemplate = true);
  }

  Future<void> _commitTemplate() async {
    final label = templateName.text.trim();
    if (label.isEmpty) {
      message(context, '请写上模板名称');
      return;
    }
    final next = [
      for (final item in templates)
        if (item.name != label) item,
      ScheduleTemplate(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: label,
        title: name.text.trim(),
        place: place.text.trim(),
        note: remark.text.trim(),
        time: time,
        repeat: !widget.editing && repeat,
        everyDays: everyDays,
        count: count,
      ),
    ];
    final kept = next.length > 30 ? next.sublist(next.length - 30) : next;
    setState(() {
      templates = kept;
      namingTemplate = false;
    });
    try {
      await widget.onTemplates?.call(kept);
      if (mounted) message(context, '模板已保存');
    } catch (_) {
      if (mounted) message(context, '模板暂时没能保存');
    }
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
  );

  Widget _chips() {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 4,
      children: [
        for (final item in scheduleTypes)
          Semantics(
            selected: type == item,
            button: true,
            child: InkWell(
              onTap: () => _setType(item),
              child: Container(
                alignment: Alignment.center,
                width: MediaQuery.textScalerOf(context).scale(16) * 2.1 + 18,
                constraints: const BoxConstraints(minHeight: 48),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      width: 2,
                      color: type == item ? teal : line,
                    ),
                  ),
                ),
                child: Text(
                  item,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: type == item
                        ? FontWeight.w700
                        : FontWeight.w400,
                    color: type == item ? teal : muted,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _dateButton() {
    return OutlinedButton.icon(
      key: const Key('schedule_date'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        backgroundColor: pageBg,
        foregroundColor: ink,
      ),
      icon: const Icon(Icons.calendar_month),
      label: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(weekdayLabel(date), style: const TextStyle(fontSize: 16)),
      ),
      onPressed: lightPress(_pickDate),
    );
  }

  Widget _timeButton({
    required String value,
    required VoidCallback onPressed,
    Key? key,
  }) {
    return OutlinedButton.icon(
      key: key,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        backgroundColor: pageBg,
        foregroundColor: ink,
      ),
      icon: const Icon(Icons.schedule),
      label: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(clockText(value), style: const TextStyle(fontSize: 16)),
      ),
      onPressed: lightPress(onPressed),
    );
  }

  Widget _whenRow() {
    if (type == '用药') return _dateButton();
    return Row(
      children: [
        Expanded(flex: 3, child: _dateButton()),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: _timeButton(
            key: const Key('schedule_time'),
            value: time,
            onPressed: _pickTime,
          ),
        ),
      ],
    );
  }

  Widget _wheel({
    required FixedExtentScrollController controller,
    required int itemCount,
    required String Function(int index) label,
    required ValueChanged<int> onSelected,
  }) {
    return SizedBox(
      height: 148,
      child: CupertinoPicker(
        scrollController: controller,
        itemExtent: 36,
        diameterRatio: 1.25,
        useMagnifier: true,
        magnification: 1.05,
        onSelectedItemChanged: (index) {
          if (syncingWheels) return;
          repeatTuned = true;
          onSelected(index);
        },
        children: [
          for (var index = 0; index < itemCount; index++)
            Center(
              child: Text(
                label(index),
                style: const TextStyle(fontSize: 18, color: ink),
              ),
            ),
        ],
      ),
    );
  }

  Widget _repeatBlock() {
    if (widget.editing) return const SizedBox.shrink();
    return Column(
      children: [
        CheckboxListTile(
          key: const Key('schedule_repeat'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          activeColor: teal,
          value: repeat,
          onChanged: (value) => _setRepeat(value ?? false),
          title: const Text('按间隔重复', style: TextStyle(fontSize: 16)),
        ),
        if (repeat)
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    const Text('间隔', style: TextStyle(color: muted)),
                    _wheel(
                      controller: everyCtrl,
                      itemCount: 60,
                      label: (index) => '${index + 1} 天',
                      onSelected: (index) => everyDays = index + 1,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    const Text('次数', style: TextStyle(color: muted)),
                    _wheel(
                      controller: countCtrl,
                      itemCount: 24,
                      label: (index) => '${index + 1} 次',
                      onSelected: (index) => count = index + 1,
                    ),
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _remarkField() {
    return TextField(
      key: const Key('schedule_remark'),
      controller: remark,
      textInputAction: TextInputAction.done,
      decoration: const InputDecoration(labelText: '备注'),
    );
  }

  Widget _slotCard(int index) {
    final slot = slotEditors[index];
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      decoration: BoxDecoration(
        color: pageBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: Key('schedule_slot_time_$index'),
                    onPressed: lightPress(() => _pickSlotTime(index)),
                    icon: const Icon(Icons.schedule),
                    label: Text(
                      clockText(slot.time),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              if (slotEditors.length > 1)
                IconButton(
                  tooltip: '去掉这个时间',
                  onPressed: lightPress(() => _removeSlot(index)),
                  icon: const Icon(Icons.close, color: muted),
                ),
            ],
          ),
          for (var medIndex = 0; medIndex < slot.meds.length; medIndex++) ...[
            TextField(
              key: Key('schedule_med_${index}_$medIndex'),
              controller: slot.meds[medIndex].name,
              textInputAction: TextInputAction.next,
              onChanged: (_) => _shareDose(index, medIndex),
              decoration: InputDecoration(
                labelText: medIndex == 0 ? '药名' : null,
                suffixIcon: slot.meds.length > 1
                    ? IconButton(
                        tooltip: '去掉',
                        onPressed: lightPress(
                          () => _removeMed(index, medIndex),
                        ),
                        icon: const Icon(Icons.close, size: 18),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Text('每片', style: TextStyle(color: muted, fontSize: 15)),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: Key('schedule_dose_${index}_$medIndex'),
                    controller: slot.meds[medIndex].dose,
                    textInputAction: TextInputAction.next,
                    style: const TextStyle(fontSize: 15),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: '剂量',
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 64,
                  child: TextField(
                    key: Key('schedule_count_${index}_$medIndex'),
                    controller: slot.meds[medIndex].count,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(2),
                    ],
                    style: const TextStyle(fontSize: 15),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: '几片',
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                const Text('片', style: TextStyle(color: muted, fontSize: 15)),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: lightPress(() => _addMed(index)),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('加一种药', style: TextStyle(fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _meds() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('用药时间'),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            '同一时间的药放在一组。',
            style: TextStyle(color: muted, fontSize: 14, height: 1.4),
          ),
        ),
        for (var index = 0; index < slotEditors.length; index++) ...[
          _slotCard(index),
          const SizedBox(height: 12),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: lightPress(_addSlot),
            icon: const Icon(Icons.add),
            label: const Text('再加一个时间', style: TextStyle(fontSize: 16)),
          ),
        ),
      ],
    );
  }

  Widget _treatment() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('schedule_place'),
          controller: place,
          decoration: const InputDecoration(labelText: '地点'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('schedule_duration'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            backgroundColor: pageBg,
            foregroundColor: ink,
          ),
          icon: const Icon(Icons.timelapse),
          label: Text(
            durationLabel(minutes),
            style: const TextStyle(fontSize: 16),
          ),
          onPressed: lightPress(_pickDuration),
        ),
      ],
    );
  }

  Widget _other() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (templates.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              '常用的安排可以存成模板，下次直接选用。',
              style: TextStyle(color: muted, fontSize: 14, height: 1.4),
            ),
          )
        else ...[
          _heading('我的模板'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final template in templates)
                InputChip(
                  label: Text(
                    template.name,
                    style: const TextStyle(fontSize: 15),
                  ),
                  onPressed: () => _applyTemplate(template),
                  onDeleted: () => _deleteTemplate(template),
                  deleteButtonTooltipMessage: '去掉模板',
                  deleteIconColor: muted,
                  backgroundColor: pageBg,
                  side: const BorderSide(color: line),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          key: const Key('schedule_name'),
          controller: name,
          decoration: const InputDecoration(labelText: '名称'),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('schedule_place'),
          controller: place,
          decoration: const InputDecoration(labelText: '地点'),
        ),
      ],
    );
  }

  Widget _templateSave() {
    if (namingTemplate) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          TextField(
            key: const Key('schedule_template_name'),
            controller: templateName,
            decoration: const InputDecoration(labelText: '模板名称'),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: lightPress(_commitTemplate),
              child: const Text('保存模板', style: TextStyle(fontSize: 16)),
            ),
          ),
        ],
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: lightPress(_startNaming),
        icon: const Icon(Icons.bookmark_add_outlined),
        label: const Text('存成模板', style: TextStyle(fontSize: 16)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return EditorFrame(
      title: widget.editing ? '改日程' : '加日程',
      busy: busy,
      onSave: _save,
      deleteLabel: '删除这个日程',
      onDelete: widget.onDelete,
      children: [
        _heading('这次是'),
        _chips(),
        const SizedBox(height: 16),
        if (type == '用药') _meds(),
        if (type == '就诊' || type == '治疗') ...[
          TextField(
            controller: name,
            decoration: InputDecoration(
              labelText: type == '就诊' ? '医院或科室（选填）' : '治疗项目（选填）',
            ),
          ),
          const SizedBox(height: 12),
          if (type == '就诊')
            TextField(
              controller: place,
              decoration: const InputDecoration(labelText: '地点（选填）'),
            ),
          const SizedBox(height: 12),
        ],
        if (type == '治疗') ...[_treatment(), const SizedBox(height: 12)],
        if (type == '其他') ...[_other(), const SizedBox(height: 12)],
        if (type == '检查') ...[_remarkField(), const SizedBox(height: 12)],
        _whenRow(),
        _repeatBlock(),
        if (type == '用药' || type == '其他' || type == '就诊') ...[
          const SizedBox(height: 4),
          _remarkField(),
        ],
        if (type == '治疗') ...[
          const SizedBox(height: 4),
          TextField(
            key: const Key('schedule_observation'),
            controller: observation,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: '观察',
              alignLabelWithHint: true,
            ),
          ),
        ],
        if (type == '其他') _templateSave(),
      ],
    );
  }
}
