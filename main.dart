import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:share_plus/share_plus.dart';

import 'library.dart';
import 'player.dart';
import 'settings.dart';
import 'share.dart';
import 'web.dart';

final share = Sharer();

const videoTypes = ['mp4', 'mkv', 'mov', 'avi', 'webm', '3gp', 'm4v', 'ts'];
const audioTypes = ['mp3', 'm4a', 'aac', 'wav', 'flac', 'ogg', 'opus'];
const photoTypes = ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'];

String typeOf(String name) => name.split('.').last.toLowerCase();

IconData iconFor(String name) {
  final type = typeOf(name);
  if (videoTypes.contains(type)) return Icons.movie;
  if (audioTypes.contains(type)) return Icons.music_note;
  if (photoTypes.contains(type)) return Icons.image;
  return Icons.insert_drive_file;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  share.start();
  settings.load();
  runApp(ListenableBuilder(
    listenable: settings,
    builder: (context, _) => MaterialApp(
      title: 'File Share',
      theme: ThemeData(
        colorSchemeSeed: themeColors[settings.color],
        brightness: settings.dark ? Brightness.dark : Brightness.light,
      ),
      home: const Home(),
    ),
  ));
}

void go(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

// Play videos and music, view photos, share everything else
void openFile(BuildContext context, String path, String name) {
  if (!File(path).existsSync()) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('File is no longer there')));
    return;
  }
  final type = typeOf(name);
  if (videoTypes.contains(type) || audioTypes.contains(type)) {
    play(context, [Clip(name, () async => path)]);
  } else if (photoTypes.contains(type)) {
    go(
        context,
        Scaffold(
          appBar: AppBar(title: Text(name), actions: [shareButton(path)]),
          body: Center(child: InteractiveViewer(child: Image.file(File(path)))),
        ));
  } else {
    shareFile(context, path);
  }
}

void shareFile(BuildContext context, String path) {
  // iPad needs a position for the share window
  final box = context.findRenderObject() as RenderBox;
  SharePlus.instance.share(ShareParams(
    files: [XFile(path)],
    sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
  ));
}

Widget shareButton(String path) => Builder(
      builder: (context) => IconButton(
        icon: const Icon(Icons.share),
        onPressed: () => shareFile(context, path),
      ),
    );

Widget fileTile(Item item, {String? subtitle}) => Builder(
      builder: (context) => ListTile(
        leading: Icon(iconFor(item.name)),
        title: Text(item.name),
        subtitle: subtitle == null ? null : Text(subtitle),
        trailing: shareButton(item.path),
        onTap: () => openFile(context, item.path, item.name),
      ),
    );

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;

  void playLast() {
    final path = settings.lastPath;
    if (path == null || !File(path).existsSync()) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Nothing played yet')));
      return;
    }
    play(context, [Clip(File(path).uri.pathSegments.last, () async => path)]);
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['Folders', 'Music', 'YouTube', 'File Transfer', 'Me'];
    return Scaffold(
      appBar: AppBar(title: Text(titles[tab])),
      body: switch (tab) {
        0 => hasLibrary ? const FoldersView() : const PickAndPlay(music: false),
        1 => hasLibrary ? const MusicView() : const PickAndPlay(music: true),
        2 => const YouTubeView(),
        3 => const TransferPage(),
        _ => const MePage(),
      },
      floatingActionButton: tab == 0
          ? FloatingActionButton(onPressed: playLast, child: const Icon(Icons.play_arrow))
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.folder), label: 'Local'),
          NavigationDestination(icon: Icon(Icons.music_note), label: 'Music'),
          NavigationDestination(icon: Icon(Icons.smart_display), label: 'YouTube'),
          NavigationDestination(icon: Icon(Icons.swap_horiz), label: 'Transfer'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Me'),
        ],
      ),
    );
  }
}

class MusicView extends StatelessWidget {
  const MusicView({super.key});

  @override
  Widget build(BuildContext context) {
    return Loader<List<AssetEntity>>(
      load: () => everything(RequestType.audio),
      builder: (context, songs) => MediaList(items: songs, shuffle: true),
    );
  }
}

// For Windows: choose files to play
class PickAndPlay extends StatelessWidget {
  const PickAndPlay({super.key, required this.music});
  final bool music;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FilledButton.icon(
        icon: const Icon(Icons.play_arrow),
        label: Text(music ? 'Choose music to play' : 'Choose videos to play'),
        onPressed: () async {
          final picked = await FilePicker.platform.pickFiles(
              allowMultiple: true, type: music ? FileType.audio : FileType.video);
          if (picked == null || !context.mounted) return;
          play(context, [for (final f in picked.files) Clip(f.name, () async => f.path)]);
        },
      ),
    );
  }
}

class TransferPage extends StatelessWidget {
  const TransferPage({super.key});

  Widget bigButton(String text, IconData icon, Color color, VoidCallback onTap) =>
      Expanded(
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: color,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(110),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [Icon(icon, size: 36), Text(text, style: const TextStyle(fontSize: 20))],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(children: [
          bigButton('SEND', Icons.upload, Colors.teal, () async {
            final paths = await chooseFiles(context);
            if (paths.isNotEmpty && context.mounted) go(context, SendPage(paths: paths));
          }),
          const SizedBox(width: 16),
          bigButton('RECEIVE', Icons.download, Colors.deepOrange,
              () => go(context, const ReceivePage())),
        ]),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.devices),
            title: const Text('Share with'),
            subtitle: const Text('Android, iPhone, PC, Tablet'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(context, const ShareWithPage()),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.history),
            title: const Text('History'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(context, const HistoryPage()),
          ),
        ),
      ],
    );
  }
}

const noNetworkText = 'Not connected. Join the same Wi-Fi on both devices, or turn on '
    'the hotspot on one phone and connect the other to it. Mobile data is not used.';

Widget noNetworkCard() => const Card(
      child: ListTile(leading: Icon(Icons.wifi_off), title: Text(noNetworkText)),
    );

class SendPage extends StatefulWidget {
  const SendPage({super.key, required this.paths});
  final List<String> paths;
  @override
  State<SendPage> createState() => _SendPageState();
}

class _SendPageState extends State<SendPage> {
  Timer? timer;

  @override
  void initState() {
    super.initState();
    share.nearby.clear();
    share.status = '';
    share.search();
    timer = Timer.periodic(const Duration(seconds: 3), (_) => share.search());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  // Ask for the PIN (and the IP address, if no device was tapped), then send
  Future<void> connect(String? ip) async {
    var host = ip ?? '';
    var code = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Connect'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (ip == null)
            TextField(
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Other device IP'),
              onChanged: (v) => host = v.trim(),
            ),
          TextField(
            autofocus: ip != null,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'PIN shown on the other device'),
            onChanged: (v) => code = v.trim(),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true), child: const Text('Send')),
        ],
      ),
    );
    if (ok == true && host.isNotEmpty && code.isNotEmpty) {
      await share.send(widget.paths, host, code);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Send ${widget.paths.length} file(s)')),
      body: ListenableBuilder(
        listenable: share,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (share.myIps.isEmpty) noNetworkCard(),
            const Text('On the other device, tap RECEIVE. Then tap it here.'),
            const SizedBox(height: 8),
            if (share.nearby.isEmpty)
              const ListTile(leading: Icon(Icons.radar), title: Text('Searching...')),
            for (final device in share.nearby.entries)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.devices),
                  title: Text('${device.value} device'),
                  subtitle: Text(device.key),
                  enabled: !share.sending,
                  onTap: () => connect(device.key),
                ),
              ),
            TextButton(
              onPressed: share.sending ? null : () => connect(null),
              child: const Text('Not listed? Enter IP address'),
            ),
            const SizedBox(height: 16),
            if (share.sending) const LinearProgressIndicator(),
            Text(share.status),
          ],
        ),
      ),
    );
  }
}

class ReceivePage extends StatefulWidget {
  const ReceivePage({super.key});
  @override
  State<ReceivePage> createState() => _ReceivePageState();
}

class _ReceivePageState extends State<ReceivePage> {
  Timer? timer;
  final opened = DateTime.now();

  @override
  void initState() {
    super.initState();
    share.receiving = true;
    share.pin = Sharer.newPin();
    share.status = '';
    share.announce();
    timer = Timer.periodic(const Duration(seconds: 3), (_) => share.announce());
  }

  @override
  void dispose() {
    share.receiving = false;
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Receive')),
      body: ListenableBuilder(
        listenable: share,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (share.myIps.isEmpty) noNetworkCard(),
            const Text('Keep this screen open'),
            SelectableText('PIN: ${share.pin}', style: const TextStyle(fontSize: 32)),
            SelectableText(
                share.myIps.isEmpty ? 'Connect to Wi-Fi' : 'IP: ${share.myIps.join('\nIP: ')}',
                style: const TextStyle(fontSize: 18)),
            const SizedBox(height: 16),
            Text(share.serverError ?? share.status),
            for (final item in share.history)
              if (!item.sent && !item.time.isBefore(opened)) fileTile(item),
          ],
        ),
      ),
    );
  }
}

class ShareWithPage extends StatefulWidget {
  const ShareWithPage({super.key});
  @override
  State<ShareWithPage> createState() => _ShareWithPageState();
}

class _ShareWithPageState extends State<ShareWithPage> {
  @override
  void initState() {
    super.initState();
    share.readMyIps();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Share with')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          ListTile(
            leading: Icon(Icons.android),
            title: Text('Android phone, tablet or PC with this app'),
            subtitle: Text('Tap RECEIVE on one device and SEND on the other.'),
          ),
          ListTile(
            leading: Icon(Icons.language),
            title: Text('iPhone or any device without the app'),
            subtitle: Text(
                'Tap RECEIVE here. On the other device, open the browser, go to '
                'http://IP:8080 using the IP shown, and type the PIN.'),
          ),
        ],
      ),
    );
  }
}

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: ListenableBuilder(
        listenable: share,
        builder: (context, _) => ListView(
          children: [
            if (share.history.isEmpty) const ListTile(title: Text('Nothing yet')),
            for (final item in share.history)
              fileTile(item,
                  subtitle: '${item.sent ? 'Sent' : 'Received'} '
                      '${item.time.toString().substring(0, 16)}'),
          ],
        ),
      ),
    );
  }
}

class MePage extends StatelessWidget {
  const MePage({super.key});

  Widget row(BuildContext context, IconData icon, String text, Widget page) => ListTile(
        leading: Icon(icon),
        title: Text(text),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => go(context, page),
      );

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        row(context, Icons.history, 'Transfer history', const HistoryPage()),
        row(context, Icons.download, 'Download from link', DownloadPage(share: share)),
        row(context, Icons.palette, 'App theme', const ThemePage()),
        row(context, Icons.settings, 'Settings', const SettingsPage()),
        row(context, Icons.help, 'Help', const ShareWithPage()),
      ],
    );
  }
}

class ThemePage extends StatelessWidget {
  const ThemePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('App theme')),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SwitchListTile(
              title: const Text('Dark mode'),
              value: settings.dark,
              onChanged: (v) {
                settings.dark = v;
                settings.save();
              },
            ),
            Wrap(spacing: 12, children: [
              for (var i = 0; i < themeColors.length; i++)
                IconButton(
                  iconSize: 48,
                  color: themeColors[i],
                  icon: Icon(settings.color == i ? Icons.check_circle : Icons.circle),
                  onPressed: () {
                    settings.color = i;
                    settings.save();
                  },
                ),
            ]),
          ],
        ),
      ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ListView(
          children: [
            SwitchListTile(
              title: const Text('Resume'),
              subtitle: const Text('Continue from where you stopped'),
              value: settings.resume,
              onChanged: (v) {
                settings.resume = v;
                settings.save();
              },
            ),
            SwitchListTile(
              title: const Text('Play next automatically'),
              value: settings.autoNext,
              onChanged: (v) {
                settings.autoNext = v;
                settings.save();
              },
            ),
            ListTile(
              title: const Text('Clear history'),
              subtitle: const Text('Transfer and playback history. Files are not deleted.'),
              onTap: () {
                share.clearHistory();
                settings.positions.clear();
                settings.lastPath = null;
                settings.save();
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('History cleared')));
              },
            ),
            const ListTile(
              title: Text('Security'),
              subtitle: Text('Transfers are not encrypted. Use your home Wi-Fi only.'),
            ),
          ],
        ),
      ),
    );
  }
}
