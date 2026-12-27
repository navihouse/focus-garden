import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_background.dart';
import 'app_controller.dart';
import 'automation_controller.dart';
import 'domain/automation.dart';
import 'domain/models.dart';
import 'domain/reports.dart';
import 'study_scraper.dart';

String _stamp(DateTime value) {
  final civil = beijing(value);
  return '${dayKey(civil)} ${minuteLabel(civil.hour * 60 + civil.minute)}';
}

Future<void> showMorningDetails(
    BuildContext context, AppController controller, MorningMessage message,
    {bool isPreview = false,
    required Future<void> Function(String) onOpenTask,
    required Future<void> Function() onPresented,
    bool Function()? canPresent}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final rendered = Completer<void>();
  final route = DialogRoute<void>(
      context: context,
      builder: (ctx) {
        if (!rendered.isCompleted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!rendered.isCompleted) rendered.complete();
          });
        }
        List<Widget> section(String title, List<Json> tasks) => [
              const SizedBox(height: 18),
              Text('$title · ${tasks.length}',
                  style: Theme.of(ctx).textTheme.titleMedium),
              if (tasks.isEmpty)
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('暂无任务')),
              for (final task in tasks)
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(task['name'] as String),
                    subtitle: Text((task['category'] as String).isEmpty
                        ? task['deadline'] as String
                        : '${task['category']}\n${task['deadline']}'),
                    trailing: controller.tasks.any((t) => t.id == task['id'])
                        ? IconButton(
                            tooltip: '查看任务',
                            icon: const Icon(Icons.open_in_new),
                            onPressed: () => onOpenTask(task['id'] as String))
                        : null),
            ];
        return AlertDialog(
            key: ValueKey('morning-detail-${message.day}'),
            title: Text('今日开始 · ${message.day}'),
            content: SizedBox(
                width: 640,
                height: MediaQuery.sizeOf(ctx).height * .6,
                child: ListView(children: [
                  Text(
                      '${isPreview ? '预览于' : '发送于'} ${_stamp(message.generatedAt)}'),
                  const SizedBox(height: 8),
                  Text(isPreview
                      ? '以下为打开时的任务状态，正式摘要将按设定时间发送。'
                      : '以下内容保留发送时的任务状态。昨日未完成仅统计昨天截止且发送时仍未完成的任务。'),
                  ...section('今日截止', message.dueToday),
                  ...section('昨日完成', message.completedYesterday),
                  ...section('昨日未完成', message.unfinishedYesterday),
                ])),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx), child: const Text('关闭'))
            ]);
      });
  final closed = navigator.push(route);
  // A hidden launch or a dialog displaced before its first frame is still unseen.
  await Future.any<void>([rendered.future, closed]);
  if (!route.isActive) return;
  if (!route.isCurrent || canPresent?.call() == false) {
    navigator.removeRoute(route);
    return;
  }
  try {
    await onPresented();
  } finally {
    await closed;
  }
}

class AutomationPage extends StatefulWidget {
  final AppController controller;
  final Future<void> Function(String id) onOpenTask;
  const AutomationPage(this.controller, {super.key, required this.onOpenTask});
  @override
  State<AutomationPage> createState() => _AutomationPageState();
}

class _AutomationPageState extends State<AutomationPage> {
  bool scraperPage = false, busy = false;
  String notice = '';
  AutomationController? get auto => widget.controller.automation;

  Future<void> execute(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      notice = '';
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(() =>
            notice = e is FormatException ? e.message : '操作未完成，请检查文件或本机环境后重试。');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseTime(bool morning) async {
    final service = auto!;
    final minute = morning
        ? service.settings.morningMinute
        : service.settings.scraperMinute;
    final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60));
    if (picked == null || !mounted) return;
    await execute(() => service.saveSettings(service.settings.copyWith({
          morning ? 'morningMinute' : 'scraperMinute':
              picked.hour * 60 + picked.minute
        })));
  }

  List<Widget> morningSettings(AutomationController service) => [
        SwitchListTile(
            key: const ValueKey('auto-morning-enabled'),
            contentPadding: EdgeInsets.zero,
            title: const Text('每日发送今日开始'),
            subtitle: const Text('生成今日截止、昨日完成和昨日逾期未完成的任务摘要。'),
            value: service.settings.morningEnabled,
            onChanged: busy
                ? null
                : (value) => execute(() => service.saveSettings(
                    service.settings.copyWith({'morningEnabled': value})))),
        Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                  key: const ValueKey('auto-morning-time'),
                  onPressed: busy ? null : () => chooseTime(true),
                  icon: const Icon(Icons.schedule),
                  label: Text(
                      '发送时间 ${minuteLabel(service.settings.morningMinute)}')),
              FilledButton(
                  key: const ValueKey('auto-send-morning'),
                  onPressed:
                      busy ? null : () => execute(service.generateMorning),
                  child: const Text('生成今日开始')),
            ]),
        const SizedBox(height: 12),
        Text(service.nextMorning == null
            ? '每日发送尚未开启。'
            : '下次发送 ${_stamp(service.nextMorning!)}'),
        const SizedBox(height: 6),
        const Text('开启后，每天首次打开会展开详情。早于发送时间时先展示预览。正式摘要每天一封，重开后可补发当天的摘要。'),
      ];

  Future<void> openMessage(MorningMessage message) =>
      execute(() => showMorningDetails(context, widget.controller, message,
          onOpenTask: widget.onOpenTask,
          onPresented: () => auto!.markRead(message.day)));

  List<Widget> inbox(AutomationController service) => [
        Text('今日开始收件箱', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        if (service.messages.isEmpty) const Text('还没有摘要。可设置发送时间，也可点击“生成今日开始”。'),
        for (final (index, message) in service.messages.indexed) ...[
          if (index != 0) const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            horizontalTitleGap: 10,
            minLeadingWidth: 24,
            key: ValueKey('auto-message-${message.day}'),
            leading: Badge(
                isLabelVisible: message.unread,
                child: Icon(Icons.wb_sunny_outlined,
                    color: message.unread
                        ? Theme.of(context).colorScheme.primary
                        : null)),
            title: Text('今日开始 · ${message.day}'),
            subtitle: Text(
                '今日截止 ${message.dueToday.length} · 昨日完成 ${message.completedYesterday.length} · 昨日未完成 ${message.unfinishedYesterday.length}'),
            onTap: busy ? null : () => openMessage(message),
            trailing: Text(message.unread ? '未读' : '已读',
                style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ];

  Future<void> importJson() async {
    await execute(() async {
      final files = await FilePicker.platform.pickFiles(
          dialogTitle: '选择脚本生成的 todos.json',
          type: FileType.custom,
          allowedExtensions: ['json']);
      final path = files?.files.single.path;
      if (path == null || auto == null) return;
      final file = File(path);
      if (await file.length() > 10 * 1024 * 1024) {
        throw const FormatException('采集结果超过 10 MB');
      }
      final payload = ScrapePayload.parse(await file.readAsString());
      final result = await auto!.importPayload(payload);
      if (mounted) setState(() => notice = result.label);
    });
  }

  Future<void> configureExpiry(AutomationController service) async {
    final old = service.settings.expiredAfterDays;
    var selected = [-1, 0, 7, 30].contains(old) ? old : -2;
    final days = TextEditingController(text: '${old > 0 ? old : 7}');
    final form = GlobalKey<FormState>();
    final route = DialogRoute<int>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
                  title: const Text('过期任务规则'),
                  content: SizedBox(
                      width: 440,
                      child: SingleChildScrollView(
                          child: Form(
                              key: form,
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    DropdownButtonFormField<int>(
                                        key: const ValueKey('auto-expiry-rule'),
                                        initialValue: selected,
                                        isExpanded: true,
                                        decoration: const InputDecoration(
                                            labelText: '忽略规则'),
                                        items: [
                                          for (final value in [
                                            0,
                                            7,
                                            30,
                                            -2,
                                            -1
                                          ])
                                            DropdownMenuItem(
                                                value: value,
                                                child: Text(value == -2
                                                    ? '自定义过期天数'
                                                    : expiredRuleLabel(value)))
                                        ],
                                        onChanged: (value) =>
                                            update(() => selected = value!)),
                                    if (selected == -2)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(top: 16),
                                          child: TextFormField(
                                              key: const ValueKey(
                                                  'auto-expiry-days'),
                                              controller: days,
                                              keyboardType:
                                                  TextInputType.number,
                                              inputFormatters: [
                                                FilteringTextInputFormatter
                                                    .digitsOnly,
                                                LengthLimitingTextInputFormatter(
                                                    4)
                                              ],
                                              decoration: const InputDecoration(
                                                  labelText: '过期超过多少天后忽略'),
                                              validator: (value) {
                                                final n =
                                                    int.tryParse(value ?? '');
                                                return n == null ||
                                                        n < 0 ||
                                                        n > 3650
                                                    ? '填写 0–3650 天'
                                                    : null;
                                              })),
                                    const SizedBox(height: 14),
                                    const Text(
                                        '7 天即一周，30 天约一个月；按当前时间向前计算，恰好 N 天的保留。'
                                        '无截止时间的任务不按天数推断。规则只影响采集和 JSON 导入，不删除已有任务。'),
                                  ])))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消')),
                    FilledButton(
                        key: const ValueKey('auto-save-expiry'),
                        onPressed: () {
                          if (form.currentState!.validate()) {
                            Navigator.pop(
                                ctx,
                                selected == -2
                                    ? int.parse(days.text)
                                    : selected);
                          }
                        },
                        child: const Text('保存'))
                  ],
                )));
    final value = await Navigator.of(context).push(route);
    await route.completed;
    days.dispose();
    if (value != null && mounted) {
      await execute(() => service.saveSettings(
          service.settings.copyWith({'expiredAfterDays': value})));
    }
  }

  Future<void> configureScraper(AutomationController service) async {
    final config = service.settings;
    final python = TextEditingController(text: config.pythonPath);
    final script = TextEditingController(text: config.scriptPath);
    final cx = TextEditingController(text: config.chaoxingCookiePath);
    final mooc = TextEditingController(text: config.moocCookiePath);
    var cxEnabled = config.chaoxing, moocEnabled = config.mooc;
    var cxEdge = config.chaoxingEdge, moocEdge = config.moocEdge;
    var groupId =
        widget.controller.groups.any((g) => g.id == config.importGroupId)
            ? config.importGroupId
            : '';
    final form = GlobalKey<FormState>();
    String? validation;
    final route = DialogRoute<AutomationSettings>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
              final useEdge =
                  (cxEnabled && cxEdge) || (moocEnabled && moocEdge);
              Widget pathField(String key, String label,
                      TextEditingController controller) =>
                  Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                                child: TextFormField(
                              key: ValueKey(key),
                              controller: controller,
                              decoration: InputDecoration(labelText: label),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                      ? '请填写或选择文件'
                                      : null,
                            )),
                            IconButton(
                                tooltip: '选择$label',
                                icon: const Icon(Icons.folder_open),
                                onPressed: () async {
                                  final selected = await FilePicker.platform
                                      .pickFiles(dialogTitle: '选择$label');
                                  final path = selected?.files.single.path;
                                  if (path != null && ctx.mounted) {
                                    controller.text = path;
                                  }
                                }),
                          ]));
              return AlertDialog(
                  title: const Text('配置学习平台采集'),
                  content: SizedBox(
                      width: 560,
                      child: SingleChildScrollView(
                          child: Form(
                              key: form,
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(useEdge
                                        ? '使用内置脚本和专用 Edge 窗口。所选 Python 需要 requests 和 playwright。'
                                        : '使用本机 Python 和已有脚本读取你的学习平台任务。Python 需要 requests 依赖。'),
                                    const SizedBox(height: 16),
                                    pathField('auto-python-path',
                                        'Python 程序或命令', python),
                                    if (!useEdge)
                                      pathField(
                                          'auto-script-path', '采集脚本', script),
                                    CheckboxListTile(
                                        contentPadding: EdgeInsets.zero,
                                        title: const Text('学习通'),
                                        value: cxEnabled,
                                        onChanged: (value) =>
                                            update(() => cxEnabled = value!)),
                                    if (cxEnabled)
                                      SwitchListTile(
                                        key: const ValueKey(
                                            'auto-chaoxing-edge'),
                                        title: const Text('使用 Edge 登录学习通'),
                                        value: cxEdge,
                                        onChanged: (value) =>
                                            update(() => cxEdge = value),
                                      ),
                                    if (cxEnabled && !cxEdge)
                                      pathField('auto-chaoxing-cookie',
                                          '学习通 Cookie 文件', cx),
                                    CheckboxListTile(
                                        contentPadding: EdgeInsets.zero,
                                        title: const Text('中国大学MOOC'),
                                        value: moocEnabled,
                                        onChanged: (value) =>
                                            update(() => moocEnabled = value!)),
                                    if (moocEnabled)
                                      SwitchListTile(
                                        key: const ValueKey('auto-mooc-edge'),
                                        title: const Text('使用 Edge 登录 MOOC'),
                                        value: moocEdge,
                                        onChanged: (value) =>
                                            update(() => moocEdge = value),
                                      ),
                                    if (moocEnabled && !moocEdge)
                                      pathField('auto-mooc-cookie',
                                          'MOOC Cookie 文件', mooc),
                                    DropdownButtonFormField<String>(
                                        key:
                                            const ValueKey('auto-import-group'),
                                        initialValue: groupId,
                                        isExpanded: true,
                                        decoration: const InputDecoration(
                                            labelText: '任务保存到'),
                                        items: [
                                          const DropdownMenuItem(
                                              value: '', child: Text('未分组')),
                                          for (final group
                                              in widget.controller.groups)
                                            DropdownMenuItem(
                                                value: group.id,
                                                child: Text(group.name,
                                                    overflow:
                                                        TextOverflow.ellipsis)),
                                        ],
                                        onChanged: (value) =>
                                            groupId = value ?? ''),
                                    const SizedBox(height: 12),
                                    if (useEdge)
                                      const Text(
                                          '保存后，在采集页分别登录。Edge 在本机单独保存各平台的登录状态，平台要求验证时需重新登录。'),
                                    if ((cxEnabled && !cxEdge) ||
                                        (moocEnabled && !moocEdge))
                                      const Text(
                                          'Cookie 文件仅在本机读取。登录过期后更新文件即可。'),
                                    if (validation != null)
                                      Text(validation!,
                                          style: TextStyle(
                                              color: Theme.of(ctx)
                                                  .colorScheme
                                                  .error)),
                                  ])))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消')),
                    FilledButton(
                        key: const ValueKey('auto-save-scraper-config'),
                        onPressed: () {
                          if (!form.currentState!.validate()) return;
                          if (!cxEnabled && !moocEnabled) {
                            update(() => validation = '请选择至少一个平台');
                            return;
                          }
                          Navigator.pop(
                              ctx,
                              config.copyWith({
                                'pythonPath': python.text.trim(),
                                'scriptPath': script.text.trim(),
                                'chaoxingCookiePath': cx.text.trim(),
                                'moocCookiePath': mooc.text.trim(),
                                'chaoxing': cxEnabled,
                                'mooc': moocEnabled,
                                'chaoxingEdge': cxEdge,
                                'moocEdge': moocEdge,
                                'importGroupId': groupId,
                              }));
                        },
                        child: const Text('保存')),
                  ]);
            }));
    final saved = await Navigator.of(context).push(route);
    await route.completed;
    for (final controller in [python, script, cx, mooc]) {
      controller.dispose();
    }
    if (saved != null && mounted) {
      await execute(() => service.saveSettings(saved));
    }
  }

  List<Widget> scraperSettings(AutomationController service) => [
        Text('学习平台任务采集', style: Theme.of(context).textTheme.titleLarge),
        if (service.supportsScraper) ...[
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              key: const ValueKey('auto-scraper-enabled'),
              title: const Text('每日自动采集'),
              subtitle: const Text('学习通和中国大学MOOC的作业、考试、测验将保存为任务。'),
              value: service.settings.scraperEnabled,
              onChanged: busy || service.scraping
                  ? null
                  : (value) => execute(() => service.saveSettings(
                      service.settings.copyWith({'scraperEnabled': value})))),
          Wrap(spacing: 10, runSpacing: 8, children: [
            OutlinedButton.icon(
                key: const ValueKey('auto-scraper-time'),
                icon: const Icon(Icons.schedule),
                onPressed:
                    busy || service.scraping ? null : () => chooseTime(false),
                label: Text(
                    '采集时间 ${minuteLabel(service.settings.scraperMinute)}')),
            OutlinedButton(
                key: const ValueKey('auto-configure-scraper'),
                onPressed: busy || service.scraping
                    ? null
                    : () => configureScraper(service),
                child: const Text('配置采集')),
            for (final login in StudyLogin.values)
              if (login.enabled(service.settings))
                OutlinedButton.icon(
                    icon: const Icon(Icons.login),
                    onPressed: busy || service.scraping
                        ? null
                        : () => execute(
                            () => openStudyLogin(service.directory, login)),
                    label: Text('登录${login.label}')),
            FilledButton(
                key: const ValueKey('auto-run-scraper'),
                onPressed: busy || service.scraping
                    ? null
                    : () => execute(service.runScraper),
                child: const Text('立即采集')),
            if (service.scraping)
              OutlinedButton(
                  onPressed: service.cancelScraper, child: const Text('取消采集')),
          ]),
          const SizedBox(height: 12),
          if (StudyLogin.values.any((login) => login.enabled(service.settings)))
            const Text('首次使用或登录过期时，在专用 Edge 窗口完成登录。关闭该窗口后点击「立即采集」。'),
          Text(service.nextScrape == null
              ? '每日采集尚未开启。'
              : '下次采集 ${_stamp(service.nextScrape!)}'),
          const SizedBox(height: 8),
          const Text('在软件打开或托盘运行时执行，重开后补跑当天已到时间的采集。'),
        ] else
          const Text(
              'Python 定时采集在 Windows 上运行。手机可导入脚本生成的 todos.json，或通过任务备份获取电脑版已采集的任务。'),
        if (service.scraping)
          const Padding(
              padding: EdgeInsets.all(12),
              child: Column(children: [
                LinearProgressIndicator(),
                SizedBox(height: 8),
                Text('正在采集，番茄钟可继续使用。')
              ])),
      ];

  List<Widget> collection(AutomationController service) => [
        _RecentScrapeDetails(
            service: service, onOpenTask: widget.onOpenTask, showSummary: true),
        const Divider(height: 28),
        Text('导入与去重', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(expiredRuleLabel(service.settings.expiredAfterDays)),
        const SizedBox(height: 6),
        Wrap(spacing: 10, runSpacing: 6, children: [
          OutlinedButton.icon(
              key: const ValueKey('auto-configure-expiry'),
              onPressed: busy || service.scraping
                  ? null
                  : () => configureExpiry(service),
              icon: const Icon(Icons.filter_alt_outlined),
              label: const Text('过期任务规则')),
          OutlinedButton.icon(
              key: const ValueKey('auto-import-json'),
              onPressed: busy || service.scraping ? null : importJson,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('导入采集结果')),
        ]),
        const SizedBox(height: 8),
        const Text('相同平台任务按来源编号去重。会保留任务完成状态、分组、子任务、备注以及手动修改。'),
      ];

  List<Widget> controls(AutomationController service) => [
        Text('自动化', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text('定时整理学习任务 · 时间均为北京时间',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 10),
        Wrap(spacing: 10, runSpacing: 8, children: [
          ChoiceChip(
              key: const ValueKey('auto-morning-tab'),
              label: Badge(
                  isLabelVisible: service.hasUnread,
                  child: const Padding(
                      padding: EdgeInsets.only(right: 6), child: Text('今日开始'))),
              selected: !scraperPage,
              onSelected: (_) => setState(() => scraperPage = false)),
          ChoiceChip(
              key: const ValueKey('auto-scraper-tab'),
              label: const Text('学习平台采集'),
              selected: scraperPage,
              onSelected: (_) => setState(() => scraperPage = true)),
        ]),
        const Divider(height: 20),
        if (notice.isNotEmpty ||
            service.error.isNotEmpty &&
                (!scraperPage ||
                    service.error != service.scrapeStatus['error']))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(notice.isNotEmpty ? notice : service.error,
                style: TextStyle(
                    color: notice.isNotEmpty
                        ? null
                        : Theme.of(context).colorScheme.error)),
          ),
        ...(scraperPage ? scraperSettings(service) : morningSettings(service)),
      ];

  @override
  Widget build(BuildContext context) {
    final service = auto;
    if (service == null) {
      return Padding(
          padding: gardenPageInsets(context),
          child: GlassPanel(
              padding: const EdgeInsets.all(20),
              child: Center(
                  child: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('自动化暂不可用'),
                TextButton(
                    onPressed: busy
                        ? null
                        : () => execute(widget.controller.initializeAutomation),
                    child: const Text('重新加载')),
              ])))));
    }
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 740;
      final padding = EdgeInsets.all(wide ? 18 : 14);
      final settings = controls(service);
      final details = scraperPage ? collection(service) : inbox(service);
      Widget scrollPanel(List<Widget> children) => GlassPanel(
            child: ListView(
              key: ValueKey(scraperPage),
              primary: false,
              padding: padding,
              children: children,
            ),
          );
      return Padding(
        padding: gardenPageInsets(context),
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: scrollPanel(settings)),
                const SizedBox(width: 16),
                Expanded(child: scrollPanel(details)),
              ])
            : scrollPanel([...settings, const Divider(height: 28), ...details]),
      );
    });
  }
}

/// The compact home preview and AUTO use the same saved collection snapshot.
class RecentScrapePanel extends StatelessWidget {
  final AutomationController service;
  final Future<void> Function(String id) onOpenTask;
  final bool showSummary;

  const RecentScrapePanel({
    super.key,
    required this.service,
    required this.onOpenTask,
    this.showSummary = false,
  });

  @override
  Widget build(BuildContext context) => GlassPanel(
      child: _RecentScrapeDetails(
          service: service,
          onOpenTask: onOpenTask,
          showSummary: showSummary,
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 18)));
}

class _RecentScrapeDetails extends StatelessWidget {
  final AutomationController service;
  final Future<void> Function(String id) onOpenTask;
  final bool showSummary;
  final EdgeInsets padding;

  const _RecentScrapeDetails({
    required this.service,
    required this.onOpenTask,
    required this.showSummary,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final record = service.scrapeStatus;
    final timestamp = record['lastRunAt'] as String?;
    final rows = record['rows'] as List?;
    final error = record['error'] as String? ?? '';
    final added =
        rows?.whereType<Json>().where((row) => row['outcome'] == '新增').length;
    final hasCount =
        added != null && timestamp != null && (error.isEmpty || added > 0);
    final details =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(hasCount ? '新增 $added 项任务' : '最近一次采集',
          style: theme.textTheme.titleLarge),
      const SizedBox(height: 5),
      Row(children: [
        const Icon(Icons.layers_outlined, size: 16),
        const SizedBox(width: 5),
        Expanded(
            child: Text(
                timestamp == null
                    ? '暂无采集记录'
                    : '${hasCount ? '最近采集  ' : ''}${_stamp(utc(timestamp))}',
                style: theme.textTheme.bodySmall)),
      ]),
    ]);

    final capsule = DecoratedBox(
      decoration: ShapeDecoration(
        color: theme.colorScheme.shadow.withValues(alpha: .25),
        shape: StadiumBorder(
            side: BorderSide(
                color: theme.colorScheme.onSurface.withValues(alpha: .18))),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Text('查看详情', style: theme.textTheme.titleSmall),
      ),
    );
    return InkWell(
      key: const ValueKey('recent-scrape'),
      onTap: timestamp == null ? null : () => _showDetails(context),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (timestamp == null)
              details
            else
              LayoutBuilder(
                  builder: (context, constraints) => constraints.maxWidth <
                          21 * MediaQuery.textScalerOf(context).scale(14)
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                              details,
                              const SizedBox(height: 8),
                              capsule
                            ])
                      : Row(children: [
                          Expanded(child: details),
                          const SizedBox(width: 8),
                          capsule
                        ])),
            if (showSummary && record['summary'] != null) ...[
              const Divider(height: 20),
              Text(record['summary'] as String),
            ],
            if (error.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(error,
                  maxLines: showSummary ? null : 2,
                  overflow: showSummary
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                  style: TextStyle(color: theme.colorScheme.error)),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showDetails(BuildContext context) async {
    final record = service.scrapeStatus;
    final rows = (record['rows'] as List?)?.map(asJson).toList();
    final missing = record['unlistedExpired'] as int? ?? 0;
    final sections = <String, List<Json>>{
      for (final label in ['新增', '更新', '保留', '忽略过期']) label: [],
    };
    for (final row in rows ?? <Json>[]) {
      sections[row['outcome']]?.add(row);
    }
    int count(String label) =>
        sections[label]!.length + (label == '忽略过期' ? missing : 0);
    final labels = sections.keys.where((label) => count(label) > 0).toList();
    var selected = labels.firstOrNull;
    await showDialog<void>(
        context: context,
        builder: (dialog) => StatefulBuilder(
              builder: (ctx, update) {
                final items = sections[selected] ?? [];
                final liveIds = service.tasks().map((task) => task.id).toSet();
                return AlertDialog(
                  title: const Text('采集任务明细'),
                  content: SizedBox(
                      width: 540,
                      height: MediaQuery.sizeOf(ctx).height * .52,
                      child: CustomScrollView(slivers: [
                        SliverList.list(children: [
                          Text(
                              '${_stamp(utc(record['lastRunAt'] as String))}\n${record['summary'] ?? ''}'),
                          if ((record['error'] as String? ?? '').isNotEmpty)
                            Text(record['error'] as String,
                                style: TextStyle(
                                    color: Theme.of(ctx).colorScheme.error)),
                          if (labels.isNotEmpty)
                            Wrap(spacing: 8, children: [
                              for (final label in labels)
                                ChoiceChip(
                                    label: Text('$label ${count(label)}'),
                                    selected: label == selected,
                                    onSelected: (_) =>
                                        update(() => selected = label)),
                            ]),
                          if (rows == null)
                            const Text('这条旧记录只保存了数量。下次采集后可以查看任务明细。')
                          else if (labels.isEmpty)
                            const Text('本次没有可列出的任务。'),
                          if (selected == '忽略过期' && missing > 0)
                            Text('采集脚本另有 $missing 项过期任务仅提供了数量。'),
                          const Divider(height: 20),
                        ]),
                        SliverList.builder(
                            itemCount: items.length,
                            itemBuilder: (_, index) {
                              final row = items[index],
                                  id = row['id'] as String?;
                              final exists = liveIds.contains(id);
                              return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(row['title'] as String),
                                  subtitle: Text([
                                    scraperPlatforms[row['platform']]!,
                                    if ((row['course'] as String).isNotEmpty)
                                      row['course'] as String,
                                    row['dueAt'] == null
                                        ? '未设截止日期'
                                        : '截止 ${_stamp(utc(row['dueAt'] as String))}',
                                    if (!exists && selected != '忽略过期')
                                      '本机任务已删除',
                                  ].join(' · ')),
                                  trailing: exists
                                      ? const Icon(Icons.chevron_right)
                                      : null,
                                  onTap: !exists
                                      ? null
                                      : () async {
                                          await onOpenTask(id!);
                                          if (ctx.mounted) {
                                            update(() {});
                                          }
                                        });
                            }),
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('关闭'))
                  ],
                );
              },
            ));
  }
}
