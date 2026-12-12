import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'app_background.dart';
import 'app_controller.dart';
import 'domain/models.dart';
import 'domain/music_library.dart';

class MusicLibraryPage extends StatefulWidget {
  final AppController controller;
  final Widget Function() playerBuilder;
  const MusicLibraryPage(this.controller,
      {super.key, required this.playerBuilder});
  @override
  State<MusicLibraryPage> createState() => _MusicLibraryPageState();
}

class _MusicLibraryPageState extends State<MusicLibraryPage> {
  AppController get c => widget.controller;
  Future<void> editName([MusicPlaylist? playlist]) async {
    final field = TextEditingController(text: playlist?.name);
    final form = GlobalKey<FormState>();
    final route = DialogRoute<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(playlist == null ? '新建歌单' : '重命名歌单'),
                content: SizedBox(
                    width: 360,
                    child: Form(
                        key: form,
                        child: TextFormField(
                            key: const ValueKey('playlist-name'),
                            controller: field,
                            autofocus: true,
                            maxLength: 80,
                            decoration:
                                const InputDecoration(labelText: '歌单名称'),
                            validator: (v) =>
                                c.playlistNameError(v, exceptId: playlist?.id),
                            onFieldSubmitted: (_) {
                              if (form.currentState!.validate()) {
                                Navigator.pop(ctx, field.text.trim());
                              }
                            }))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () {
                        if (form.currentState!.validate()) {
                          Navigator.pop(ctx, field.text.trim());
                        }
                      },
                      child: Text(playlist == null ? '创建并打开' : '保存'))
                ]));
    final name = await Navigator.of(context).push(route);
    if (name != null) {
      await c.perform(() async {
        if (playlist == null) {
          await c.createPlaylist(name);
        } else {
          await c.renamePlaylist(playlist.id, name);
        }
      });
    }
    await route.completed;
    field.dispose();
  }

  Future<void> delete(MusicPlaylist playlist) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('删除歌单？'),
                content: Text('删除“${playlist.name}”及其中的歌曲引用，原音频文件和其他歌单不受影响。'
                    '${playlist.id == c.currentPlaylist.id ? '当前歌单的音乐将停止。' : ''}'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('删除'))
                ]));
    if (confirmed == true) await c.perform(() => c.deletePlaylist(playlist.id));
  }

  Future<void> importFiles() async {
    final targetId = c.currentPlaylist.id;
    // File picking is outside the controller queue so Windows checkpoints keep running.
    try {
      final files = await FilePicker.platform.pickFiles(
          allowMultiple: true,
          type: FileType.custom,
          allowedExtensions: ['mp3', 'flac', 'wav', 'm4a', 'ogg', 'aac']);
      if (files == null || !mounted) return;
      await c.perform(() => c.importMusicFiles(targetId, [
            for (final f in files.files)
              if (f.path != null) {'name': f.name, 'path': f.path!}
          ]));
    } catch (_) {
      await c.perform(() async {
        c.message = '音乐导入未完成，请重新选择可访问的本地音频文件。';
      });
    }
  }

  Future<void> transfer(Json track, {required bool copy}) async {
    final from = c.currentPlaylist.id;
    final target = await showDialog<String>(
        context: context,
        builder: (ctx) =>
            SimpleDialog(title: Text(copy ? '复制到歌单' : '移动到歌单'), children: [
              for (final list in c.playlists.where((p) => p.id != from))
                SimpleDialogOption(
                    key: ValueKey('transfer-to-${list.id}'),
                    onPressed: () => Navigator.pop(ctx, list.id),
                    child: Row(children: [
                      const Icon(Icons.folder_outlined),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(list.name,
                              maxLines: 2, overflow: TextOverflow.ellipsis))
                    ])),
            ]));
    if (target != null) {
      await c.perform(() =>
          c.transferTrack(from, track['id'] as String, target, copy: copy));
    }
  }

  Widget playlistMenu(MusicPlaylist list) => PopupMenuButton<String>(
      key: ValueKey('playlist-menu-${list.id}'),
      tooltip: '歌单选项',
      onSelected: (v) => v == 'rename' ? editName(list) : delete(list),
      itemBuilder: (_) => const [
            PopupMenuItem(value: 'rename', child: Text('重命名歌单')),
            PopupMenuItem(value: 'delete', child: Text('删除歌单')),
          ]);
  Widget folder(MusicPlaylist list, {bool compact = false}) {
    final selected = list.id == c.currentPlaylist.id;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final icon = Icon(selected ? Icons.folder : Icons.folder_outlined,
        color: selected ? colors.primary : colors.onSurfaceVariant);
    return Semantics(
        selected: selected,
        button: true,
        child: Material(
            key: ValueKey('playlist-${list.id}'),
            color: selected
                ? colors.primary.withValues(alpha: .16)
                : colors.onSurface.withValues(alpha: .055),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(17),
                side: BorderSide(
                    color: selected
                        ? colors.primary.withValues(alpha: .75)
                        : Colors.transparent,
                    width: 1)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => c.perform(() => c.selectPlaylist(list.id)),
              child: compact
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 6, 8),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              icon,
                              const Spacer(),
                              playlistMenu(list)
                            ]),
                            Text(list.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall),
                            Text(
                                '${list.tracks.length} 首${selected ? ' · 当前歌单' : ''}',
                                style: theme.textTheme.bodySmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ]))
                  : ListTile(
                      contentPadding: const EdgeInsets.only(left: 12, right: 4),
                      horizontalTitleGap: 8,
                      minLeadingWidth: 24,
                      leading: icon,
                      title: Text(list.name,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${list.tracks.length} 首'),
                      trailing: playlistMenu(list)),
            )));
  }

  Widget get folderHeader => Row(children: [
        Expanded(
            child: Text('我的歌单', style: Theme.of(context).textTheme.titleLarge)),
        IconButton(
            key: const ValueKey('new-playlist'),
            tooltip: '新建歌单',
            onPressed: editName,
            icon: const Icon(Icons.create_new_folder_outlined))
      ]);
  List<Widget> get contents {
    final theme = Theme.of(context);
    final hint = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return [
      Row(children: [
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(c.currentPlaylist.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge),
          Text('${c.tracks.length} 首 · 仅播放当前歌单', style: hint),
        ])),
        const SizedBox(width: 8),
        FilledButton.icon(
            key: const ValueKey('add-playlist-files'),
            onPressed: importFiles,
            icon: const Icon(Icons.add),
            label: const Text('添加文件')),
      ]),
      const SizedBox(height: 16),
      widget.playerBuilder(),
      const SizedBox(height: 8),
      Text(c.android ? '音乐保存在本机，歌单和音乐不随任务备份传输。' : '移动本地文件后需重新添加。歌单和音乐不随任务备份传输。',
          style: hint),
      Text(
          c.android
              ? '开始专注后播放当前歌单。暂停、结束和休息时暂停音乐。'
              : '可直接试听当前歌单。暂停计时、结束和休息时暂停音乐。',
          style: hint),
      Text('播放中切换歌单会从新歌单第一首继续。切到空歌单会停止播放。', style: hint),
      const Divider(height: 24),
      if (c.tracks.isEmpty)
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('这个歌单还没有歌曲。点击“添加文件”，导入 MP3、FLAC、WAV、M4A、OGG 或 AAC。')),
      for (final (index, track) in c.tracks.indexed) ...[
        if (index > 0) const Divider(height: 1),
        ListTile(
            key: ValueKey('song-${c.currentPlaylist.id}-${track['id']}'),
            contentPadding: EdgeInsets.zero,
            horizontalTitleGap: 10,
            minLeadingWidth: 24,
            selected: index == c.trackIndex && c.playing,
            leading: Icon(index == c.trackIndex && c.playing
                ? Icons.graphic_eq
                : Icons.music_note_outlined),
            title: Text(track['name'] as String,
                maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(track['path'] as String,
                maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => c.perform(() => c.music('select', index)),
            trailing: PopupMenuButton<String>(
                key: ValueKey('song-menu-${track['id']}'),
                tooltip: '歌曲选项',
                onSelected: (action) {
                  if (action == 'remove') {
                    c.perform(() => c.removeTrack(
                        c.currentPlaylist.id, track['id'] as String));
                  } else {
                    transfer(track, copy: action == 'copy');
                  }
                },
                itemBuilder: (_) => [
                      PopupMenuItem(
                          value: 'move',
                          enabled: c.playlists.length > 1,
                          child: const Text('移动到歌单')),
                      PopupMenuItem(
                          value: 'copy',
                          enabled: c.playlists.length > 1,
                          child: const Text('复制到歌单')),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                          value: 'remove', child: Text('从当前歌单移除')),
                    ])),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: c,
      builder: (context, _) => LayoutBuilder(builder: (context, constraints) {
            final wide = constraints.maxWidth >= 740;
            return Padding(
                padding: gardenPageInsets(context),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide) ...[
                        SizedBox(
                            width: 250,
                            child: GlassPanel(
                                padding: const EdgeInsets.all(14),
                                child: Column(children: [
                                  folderHeader,
                                  const SizedBox(height: 8),
                                  Expanded(
                                      child: ListView.separated(
                                          primary: false,
                                          itemCount: c.playlists.length,
                                          separatorBuilder: (_, index) =>
                                              const SizedBox(height: 8),
                                          itemBuilder: (_, i) =>
                                              folder(c.playlists[i]))),
                                ]))),
                        const SizedBox(width: 16),
                      ],
                      Expanded(
                          child: GlassPanel(
                              child: ListView(
                                  primary: false,
                                  padding: EdgeInsets.all(wide ? 20 : 14),
                                  children: [
                            if (!wide) ...[
                              folderHeader,
                              const SizedBox(height: 6),
                              SizedBox(
                                  height: 68 +
                                      MediaQuery.textScalerOf(context)
                                          .scale(47),
                                  child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      itemCount: c.playlists.length,
                                      separatorBuilder: (_, index) =>
                                          const SizedBox(width: 8),
                                      itemBuilder: (_, i) => SizedBox(
                                          width: 176,
                                          child: folder(c.playlists[i],
                                              compact: true)))),
                              const SizedBox(height: 16),
                            ],
                            ...contents,
                          ]))),
                    ]));
          }));
}
