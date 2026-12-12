import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_controller.dart';
import 'domain/models.dart';
import 'domain/reports.dart';
import 'group_editor.dart';
import 'deadline_picker.dart';
import 'notes_controller.dart';
import 'notes_editor.dart';

class TaskEditor extends StatefulWidget {
  final TaskItem? task;
  final List<TaskGroup> groups;
  const TaskEditor({super.key, this.task, this.groups = const []});
  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _SubtaskDraft {
  final String id;
  final TextEditingController name;
  final FocusNode focus = FocusNode();
  bool completed;
  _SubtaskDraft(SubtaskItem item)
      : id = item.id,
        name = TextEditingController(text: item.name),
        completed = item.completed;
}

class _TaskEditorState extends State<TaskEditor> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.task?.name);
  late final category = TextEditingController(text: widget.task?.category);
  late final estimate =
      TextEditingController(text: '${widget.task?.estimate ?? 1}');
  late final notes =
      NotesController(widget.task?.notes ?? '', widget.task?.noteLinks ?? []);
  final nextStep = TextEditingController();
  final nextFocus = FocusNode();
  String? stepError;
  String? soundError;
  int soundRequest = 0;
  late final subtasks =
      (widget.task?.subtasks ?? []).map(_SubtaskDraft.new).toList();
  // Keep removed controllers alive until the dialog finishes its exit frame.
  final retired = <_SubtaskDraft>[];
  late String status = widget.task?.status ?? 'todo';
  late bool important = widget.task?.important ?? false;
  late DateTime? due = widget.task?.due;
  late TimeOfDay? dueTime = widget.task?.dueAt == null
      ? null
      : TimeOfDay.fromDateTime(beijing(widget.task!.dueAt!));
  DateTime? get draftDueAt {
    if (due == null || dueTime == null) return null;
    final previous = widget.task?.dueAt;
    if (previous != null) {
      final civil = beijing(previous);
      if (civil.year == due!.year &&
          civil.month == due!.month &&
          civil.day == due!.day &&
          civil.hour == dueTime!.hour &&
          civil.minute == dueTime!.minute) {
        return previous;
      }
    }
    return civilUtc(DateTime.utc(
        due!.year, due!.month, due!.day, dueTime!.hour, dueTime!.minute));
  }

  late String groupId = widget.groups.any((g) => g.id == widget.task?.groupId)
      ? widget.task!.groupId
      : '';

  @override
  void dispose() {
    for (final field in [
      name,
      category,
      estimate,
      notes,
      nextStep,
      ...subtasks.map((s) => s.name),
      ...retired.map((s) => s.name)
    ]) {
      field.dispose();
    }
    nextFocus.dispose();
    for (final step in [...subtasks, ...retired]) {
      step.focus.dispose();
    }
    super.dispose();
  }

  void addStep() {
    final value = nextStep.text.trim();
    if (value.isEmpty || value.length > 200 || subtasks.length >= 200) return;
    setState(() {
      subtasks.add(
          _SubtaskDraft(SubtaskItem(id: AppController.uuid.v4(), name: value)));
      nextStep.clear();
    });
    nextFocus.requestFocus();
  }

  void save() {
    // ReorderableListView builds rows lazily; validate off-screen drafts too.
    if (subtasks
        .any((s) => s.name.text.trim().isEmpty || s.name.text.length > 200)) {
      setState(() => stepError = '请填写所有子任务名称（最多 200 字），或从菜单删除空白子任务。');
      return;
    }
    setState(() => stepError = null);
    if (!form.currentState!.validate()) return;
    if (nextStep.text.trim().isNotEmpty) {
      if (subtasks.length >= 200) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('每个任务最多 200 个子任务')));
        return;
      }
      addStep();
    }
    final task = TaskItem.fromJson(TaskItem(
      id: widget.task?.id ?? AppController.uuid.v4(),
      name: name.text.trim(),
      category: category.text.trim(),
      estimate: int.parse(estimate.text),
      status: status,
      important: important,
      groupId: groupId,
      due: due,
      dueAt: draftDueAt,
      notes: notes.text,
      noteLinks: notes.links,
      sortOrder: widget.task?.sortOrder,
      completedAt: widget.task?.completedAt,
      subtasks: subtasks
          .map((s) => SubtaskItem(
              id: s.id, name: s.name.text.trim(), completed: s.completed))
          .toList(),
      modified: DateTime.now().toUtc(),
    ).toJson());
    Navigator.pop(context, task);
  }

  Future<void> toggleSubtask(_SubtaskDraft step, bool completed) async {
    final ring = completed && !step.completed;
    final request = ++soundRequest;
    setState(() {
      step.completed = completed;
      soundError = null;
    });
    if (!ring) return;
    final played = await AppController.playCompletionSound();
    if (!played && mounted && request == soundRequest) {
      setState(() => soundError = '子任务已勾选完成，提示音暂时无法播放。');
    }
  }

  Widget estimateAndStatus() => LayoutBuilder(builder: (context, bounds) {
        const gap = 12.0;
        final half = (bounds.maxWidth - gap) / 2;
        final width = half >= 9.5 * MediaQuery.textScalerOf(context).scale(16)
            ? half
            : bounds.maxWidth;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          SizedBox(
              width: width,
              child: TextFormField(
                  key: const ValueKey('task-estimate'),
                  controller: estimate,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(3),
                  ],
                  decoration: const InputDecoration(labelText: '预计番茄数'),
                  validator: (v) {
                    final n = int.tryParse(v ?? '') ?? 0;
                    return n < 1 || n > 999 ? '填写 1–999' : null;
                  })),
          SizedBox(
              width: width,
              child: DropdownButtonFormField<String>(
                  key: const ValueKey('task-status'),
                  initialValue: status,
                  isExpanded: true,
                  borderRadius: BorderRadius.circular(18),
                  decoration: const InputDecoration(labelText: '状态'),
                  items: const [
                    DropdownMenuItem(value: 'todo', child: Text('待办')),
                    DropdownMenuItem(value: 'doing', child: Text('进行中')),
                    DropdownMenuItem(value: 'done', child: Text('已完成')),
                  ],
                  onChanged: (v) => setState(() => status = v!))),
        ]);
      });

  Widget deadlineField() => InputDecorator(
      key: const ValueKey('task-deadline'),
      decoration: const InputDecoration(labelText: '截止日期和时间'),
      child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(due == null
                ? '未设置'
                : '${dayKey(due!)} · ${dueTime == null ? '全天' : dueTime!.format(context)}'),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              TextButton(
                  key: const ValueKey('task-deadline-edit'),
                  onPressed: () async {
                    final picked = await pickTaskDeadline(context,
                        date: due, time: dueTime);
                    if (picked != null && mounted) {
                      setState(() {
                        due = picked.date;
                        dueTime = picked.time;
                      });
                    }
                  },
                  child: const Text('选择日期和时间')),
              IconButton(
                  tooltip: '清除截止日期',
                  onPressed: due == null
                      ? null
                      : () => setState(() {
                            due = null;
                            dueTime = null;
                          }),
                  icon: const Icon(Icons.clear)),
            ]),
          ]));

  @override
  Widget build(BuildContext context) => Form(
      key: form,
      child: AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        titlePadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(child: Text(widget.task == null ? '新建任务' : '任务详情')),
                IconButton(
                  key: const ValueKey('edit-task-star'),
                  tooltip: important ? '取消重要标记' : '标为重要任务',
                  isSelected: important,
                  selectedIcon: Icon(Icons.star,
                      color: Theme.of(context).colorScheme.tertiary),
                  icon: const Icon(Icons.star_border),
                  onPressed: () => setState(() => important = !important),
                ),
              ]),
              const SizedBox(height: 12),
              // Keep the editable task identity outside the scrolling detail body.
              // Space above the outline also protects its floating label from clipping.
              TextFormField(
                  key: const ValueKey('task-name'),
                  controller: name,
                  minLines: 1,
                  maxLines: MediaQuery.sizeOf(context).height -
                              MediaQuery.viewInsetsOf(context).bottom <
                          600
                      ? 2
                      : 3,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.next,
                  onFieldSubmitted: (_) => nextFocus.requestFocus(),
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLength: 200,
                  decoration: const InputDecoration(
                      labelText: '任务名称',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      alignLabelWithHint: true,
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 14, vertical: 12)),
                  validator: (v) => v!.trim().isEmpty
                      ? '请填写任务名称'
                      : v.length > 200
                          ? '最多 200 字'
                          : null),
            ]),
        content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
                key: const ValueKey('task-details-scroll'),
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DropdownButtonFormField<String>(
                          key: const ValueKey('task-group'),
                          initialValue: groupId,
                          isExpanded: true,
                          borderRadius: BorderRadius.circular(18),
                          decoration: InputDecoration(
                              labelText: '任务分组',
                              helperText: widget.groups.isEmpty
                                  ? '在任务页点击“分组”可新建分组'
                                  : null),
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('未分组')),
                            for (final group in widget.groups)
                              DropdownMenuItem(
                                  value: group.id,
                                  child: Row(children: [
                                    groupDot(group, size: 10),
                                    const SizedBox(width: 8),
                                    Flexible(
                                        child: Text(group.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis))
                                  ])),
                          ],
                          onChanged: (v) => setState(() => groupId = v ?? '')),
                      const SizedBox(height: 12),
                      Text(
                          '子任务 · ${subtasks.where((s) => s.completed).length}/${subtasks.length} 完成',
                          style: Theme.of(context).textTheme.titleSmall),
                      if (soundError != null)
                        Semantics(
                            liveRegion: true,
                            child: Text(soundError!,
                                key: const ValueKey('subtask-sound-error'),
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.error))),
                      const SizedBox(height: 6),
                      SizedBox(
                        height:
                            (subtasks.length * 56.0).clamp(0, 280).toDouble(),
                        child: ReorderableListView.builder(
                          key: const ValueKey('subtask-list'),
                          buildDefaultDragHandles: false,
                          itemCount: subtasks.length,
                          onReorderItem: (oldIndex, newIndex) => setState(() {
                            final step = subtasks.removeAt(oldIndex);
                            subtasks.insert(newIndex, step);
                          }),
                          itemBuilder: (context, index) {
                            final entry = (index, subtasks[index]);
                            return Row(
                                key: ValueKey('step-${entry.$2.id}'),
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Checkbox(
                                      shape: const CircleBorder(),
                                      value: entry.$2.completed,
                                      semanticLabel:
                                          '完成子任务 ${entry.$2.name.text}',
                                      onChanged: (v) =>
                                          toggleSubtask(entry.$2, v!)),
                                  Expanded(
                                      child: TextFormField(
                                          key: ValueKey(
                                              'step-name-${entry.$2.id}'),
                                          controller: entry.$2.name,
                                          focusNode: entry.$2.focus,
                                          textInputAction: TextInputAction.next,
                                          onFieldSubmitted: (_) =>
                                              entry.$1 + 1 < subtasks.length
                                                  ? subtasks[entry.$1 + 1]
                                                      .focus
                                                      .requestFocus()
                                                  : nextFocus.requestFocus(),
                                          maxLength: 200,
                                          style: TextStyle(
                                              decoration: entry.$2.completed
                                                  ? TextDecoration.lineThrough
                                                  : null),
                                          decoration: const InputDecoration(
                                              hintText: '子任务', counterText: ''),
                                          validator: (v) => v!.trim().isEmpty
                                              ? '请填写子任务，或从菜单删除'
                                              : v.length > 200
                                                  ? '最多 200 字'
                                                  : null)),
                                  MouseRegion(
                                      cursor: SystemMouseCursors.grab,
                                      child: ReorderableDragStartListener(
                                          key: ValueKey(
                                              'step-drag-${entry.$2.id}'),
                                          index: entry.$1,
                                          child: PopupMenuButton<String>(
                                              tooltip: '拖动排序，点击删除',
                                              onSelected: (action) =>
                                                  setState(() {
                                                    retired.add(subtasks
                                                        .removeAt(entry.$1));
                                                  }),
                                              itemBuilder: (_) => const [
                                                    PopupMenuItem(
                                                        value: 'remove',
                                                        child: Text('删除子任务')),
                                                  ]))),
                                ]);
                          },
                        ),
                      ),
                      if (stepError != null)
                        Text(stepError!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                      const SizedBox(height: 8),
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                                child: TextFormField(
                                    key: const ValueKey('new-subtask'),
                                    controller: nextStep,
                                    focusNode: nextFocus,
                                    textInputAction: TextInputAction.next,
                                    onEditingComplete: () {},
                                    enabled: subtasks.length < 200,
                                    maxLength: 200,
                                    onFieldSubmitted: (_) => addStep(),
                                    decoration: const InputDecoration(
                                        hintText: '添加下一步', counterText: ''),
                                    validator: (v) => (v?.length ?? 0) > 200
                                        ? '最多 200 字'
                                        : null)),
                            IconButton.filledTonal(
                                tooltip: '添加子任务',
                                onPressed:
                                    subtasks.length < 200 ? addStep : null,
                                icon: const Icon(Icons.add)),
                          ]),
                      const SizedBox(height: 14),
                      NotesEditor(controller: notes),
                      const SizedBox(height: 12),
                      TextFormField(
                          controller: category,
                          maxLength: 100,
                          decoration: const InputDecoration(labelText: '科目或项目'),
                          validator: (v) =>
                              (v?.length ?? 0) > 100 ? '最多 100 字' : null),
                      const SizedBox(height: 12),
                      estimateAndStatus(),
                      const SizedBox(height: 14),
                      deadlineField(),
                    ]))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(onPressed: save, child: const Text('保存'))
        ],
      ));
}
