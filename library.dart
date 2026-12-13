// Videos, photos and music found on the phone, and the file chooser for sending.
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import 'player.dart';

// Windows has no media library, so it uses the file chooser instead
final hasLibrary = Platform.isAndroid || Platform.isIOS;

Future<bool>? _permission;

Future<bool> allowed() {
  return _permission ??= PhotoManager.requestPermissionExtend(
    requestOption: PermissionRequestOption(
      androidPermission: AndroidPermission(type: RequestType.all, mediaLocation: false),
    ),
  ).then((state) {
    if (!state.hasAccess) _permission = null;
    return state.hasAccess;
  });
}

Future<List<AssetEntity>> allOf(AssetPathEntity folder) async =>
    folder.getAssetListRange(start: 0, end: await folder.assetCountAsync);

Future<List<AssetEntity>> everything(RequestType type) async {
  if (!await allowed()) throw 'denied';
  final folders = await PhotoManager.getAssetPathList(type: type, onlyAll: true);
  return folders.isEmpty ? [] : allOf(folders.first);
}

String nameOf(AssetEntity a) => a.title ?? 'file';

Clip clipOf(AssetEntity a) => Clip(nameOf(a), () async => (await a.file)?.path);

String length(Duration d) {
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
}

// Shows a loading circle, then the result, or a button to ask for permission
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder});
  final Future<T> Function() load;
  final Widget Function(BuildContext, T) builder;
  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  late Future<T> future = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Permission is needed to show your files'),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => setState(() {
                  future = widget.load();
                }),
                child: const Text('Try again'),
              ),
              TextButton(
                onPressed: PhotoManager.openSetting,
                child: const Text('Open phone settings'),
              ),
            ]),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        return widget.builder(context, snapshot.data as T);
      },
    );
  }
}

class Thumb extends StatefulWidget {
  const Thumb(this.asset, {super.key});
  final AssetEntity asset;
  @override
  State<Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<Thumb> {
  late final Future<Uint8List?> data = widget.asset.type == AssetType.audio
      ? Future.value(null)
      : widget.asset.thumbnailDataWithSize(const ThumbnailSize(200, 150));

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 80,
      height: 56,
      child: FutureBuilder<Uint8List?>(
        future: data,
        builder: (context, snapshot) => snapshot.data == null
            ? Icon(widget.asset.type == AssetType.audio ? Icons.music_note : Icons.movie)
            : Image.memory(snapshot.data!, fit: BoxFit.cover),
      ),
    );
  }
}

// ---------- Local tab: video folders ----------
class FoldersView extends StatefulWidget {
  const FoldersView({super.key});
  @override
  State<FoldersView> createState() => _FoldersViewState();
}

class _FoldersViewState extends State<FoldersView> {
  int reload = 0;

  Future<List<(AssetPathEntity, int)>> load() async {
    if (!await allowed()) throw 'denied';
    final folders =
        await PhotoManager.getAssetPathList(type: RequestType.video, hasAll: false);
    return [for (final f in folders) (f, await f.assetCountAsync)];
  }

  @override
  Widget build(BuildContext context) {
    return Loader<List<(AssetPathEntity, int)>>(
      key: ValueKey(reload),
      load: load,
      builder: (context, folders) => RefreshIndicator(
        onRefresh: () async => setState(() => reload++),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (folders.isEmpty) const ListTile(title: Text('No videos found')),
            for (final (folder, count) in folders)
              ListTile(
                leading: const Icon(Icons.folder, size: 48),
                title: Text(folder.name),
                subtitle: Text('$count videos'),
                onTap: () => Navigator.push(context,
                    MaterialPageRoute<void>(builder: (_) => VideoList(folder: folder))),
              ),
          ],
        ),
      ),
    );
  }
}

class VideoList extends StatelessWidget {
  const VideoList({super.key, required this.folder});
  final AssetPathEntity folder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(folder.name)),
      body: Loader<List<AssetEntity>>(
        load: () => allOf(folder),
        builder: (context, videos) => MediaList(items: videos),
      ),
    );
  }
}

// List with search, used for videos and music
class MediaList extends StatefulWidget {
  const MediaList({super.key, required this.items, this.shuffle = false});
  final List<AssetEntity> items;
  final bool shuffle;
  @override
  State<MediaList> createState() => _MediaListState();
}

class _MediaListState extends State<MediaList> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final shown = widget.items
        .where((a) => nameOf(a).toLowerCase().contains(query.toLowerCase()))
        .toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Row(children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search'),
              onChanged: (text) => setState(() => query = text),
            ),
          ),
          if (widget.shuffle && shown.isNotEmpty)
            TextButton.icon(
              onPressed: () =>
                  play(context, [for (final a in shown) clipOf(a)]..shuffle()),
              icon: const Icon(Icons.shuffle),
              label: const Text('Shuffle all'),
            ),
        ]),
      ),
      Expanded(
        child: ListView.builder(
          itemCount: shown.length,
          itemBuilder: (context, i) => ListTile(
            key: ValueKey(shown[i].id),
            leading: Thumb(shown[i]),
            title: Text(nameOf(shown[i]), maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(length(shown[i].videoDuration)),
            onTap: () => play(context, [for (final a in shown) clipOf(a)], i),
          ),
        ),
      ),
    ]);
  }
}

// ---------- Choose files to send ----------
Future<List<String>> chooseFiles(BuildContext context) async {
  if (!hasLibrary) {
    final picked = await FilePicker.platform.pickFiles(allowMultiple: true);
    return [for (final f in picked?.files ?? <PlatformFile>[]) f.path!];
  }
  final chosen = await Navigator.push<List<String>>(
      context, MaterialPageRoute(builder: (_) => const PickerPage()));
  return chosen ?? [];
}

class PickerPage extends StatefulWidget {
  const PickerPage({super.key});
  @override
  State<PickerPage> createState() => _PickerPageState();
}

class _PickerPageState extends State<PickerPage> {
  final assets = <String, AssetEntity>{};
  final files = <String>{};
  bool preparing = false;

  Future<void> addFiles() async {
    final picked = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (picked == null || !mounted) return;
    setState(() => files.addAll([for (final f in picked.files) f.path!]));
  }

  Future<void> done() async {
    setState(() => preparing = true);
    final paths = <String>[...files];
    for (final asset in assets.values) {
      final file = await asset.file;
      if (file != null) paths.add(file.path);
    }
    if (mounted) Navigator.pop(context, paths);
  }

  Widget tab(RequestType type) => Loader<List<AssetEntity>>(
        load: () => everything(type),
        builder: (context, items) => ListView.builder(
          itemCount: items.length,
          itemBuilder: (context, i) => CheckboxListTile(
            key: ValueKey(items[i].id),
            secondary: Thumb(items[i]),
            title: Text(nameOf(items[i]), maxLines: 2, overflow: TextOverflow.ellipsis),
            value: assets.containsKey(items[i].id),
            onChanged: (on) => setState(() {
              if (on == true) {
                assets[items[i].id] = items[i];
              } else {
                assets.remove(items[i].id);
              }
            }),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final count = assets.length + files.length;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Select files to share'),
          bottom: const TabBar(tabs: [
            Tab(icon: Icon(Icons.movie), text: 'Videos'),
            Tab(icon: Icon(Icons.image), text: 'Photos'),
            Tab(icon: Icon(Icons.music_note), text: 'Audio'),
            Tab(icon: Icon(Icons.insert_drive_file), text: 'Files'),
          ]),
        ),
        body: TabBarView(children: [
          tab(RequestType.video),
          tab(RequestType.image),
          tab(RequestType.audio),
          ListView(padding: const EdgeInsets.all(16), children: [
            FilledButton(onPressed: addFiles, child: const Text('Browse all files')),
            for (final path in files)
              ListTile(
                title: Text(File(path).uri.pathSegments.last),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => files.remove(path)),
                ),
              ),
          ]),
        ]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton(
              onPressed: count == 0 || preparing ? null : done,
              child: Text(preparing ? 'Preparing...' : 'SHARE NOW ($count)'),
            ),
          ),
        ),
      ),
    );
  }
}
