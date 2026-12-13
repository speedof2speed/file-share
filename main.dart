import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:share_plus/share_plus.dart';

import 'share.dart';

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
  runApp(MaterialApp(
    title: 'File Share',
    theme: ThemeData(colorSchemeSeed: Colors.teal, brightness: Brightness.dark),
    home: const Home(),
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
    go(context, PlayerPage(path: path, name: name));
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
  int tab = 2;

  @override
  Widget build(BuildContext context) {
    const titles = ['Local', 'Music', 'File Share', 'Me'];
    return Scaffold(
      appBar: AppBar(title: Text(titles[tab])),
      body: ListenableBuilder(
        listenable: share,
        builder: (context, _) => switch (tab) {
          0 => const FilesPage(music: false),
          1 => const FilesPage(music: true),
          2 => const TransferPage(),
          _ => const MePage(),
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.folder), label: 'Local'),
          NavigationDestination(icon: Icon(Icons.music_note), label: 'Music'),
          NavigationDestination(icon: Icon(Icons.swap_horiz), label: 'Transfer'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Me'),
        ],
      ),
    );
  }
}

class FilesPage extends StatelessWidget {
  const FilesPage({super.key, required this.music});
  final bool music;

  Future<void> open(BuildContext context) async {
    final picked = await FilePicker.platform
        .pickFiles(type: music ? FileType.audio : FileType.video);
    final path = picked?.files.single.path;
    if (path == null || !context.mounted) return;
    go(context, PlayerPage(path: path, name: picked!.files.single.name));
  }

  @override
  Widget build(BuildContext context) {
    final items = share.history
        .where((i) => !i.sent)
        .where((i) => !music || audioTypes.contains(typeOf(i.name)))
        .toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.icon(
          onPressed: () => open(context),
          icon: const Icon(Icons.play_arrow),
          label: Text(music ? 'Play music from this device' : 'Play a video from this device'),
        ),
        const SizedBox(height: 16),
        Text(music ? 'Received music' : 'Received files'),
        if (items.isEmpty) const ListTile(title: Text('Nothing yet')),
        for (final item in items) fileTile(item),
      ],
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
          bigButton('SEND', Icons.upload, Colors.teal, () => go(context, const SendPage())),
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

class SendPage extends StatefulWidget {
  const SendPage({super.key});
  @override
  State<SendPage> createState() => _SendPageState();
}

class _SendPageState extends State<SendPage> {
  final ipBox = TextEditingController();
  final pinBox = TextEditingController();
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
    ipBox.dispose();
    pinBox.dispose();
    super.dispose();
  }

  Future<void> choose(FileType type) async {
    final host = ipBox.text.trim();
    final code = pinBox.text.trim();
    if (host.isEmpty || code.isEmpty) {
      share.show('Tap a device and type its PIN first');
      return;
    }
    final picked = await FilePicker.platform.pickFiles(allowMultiple: true, type: type);
    if (picked == null) return;
    await share.send([for (final f in picked.files) f.path!], host, code);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Send')),
      body: ListenableBuilder(
        listenable: share,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('On the other device, tap RECEIVE. Then tap it here.'),
            if (share.nearby.isEmpty)
              const ListTile(leading: Icon(Icons.radar), title: Text('Searching...')),
            for (final device in share.nearby.entries)
              ListTile(
                leading: const Icon(Icons.devices),
                title: Text('${device.value} device'),
                subtitle: Text(device.key),
                selected: ipBox.text == device.key,
                onTap: () => setState(() => ipBox.text = device.key),
              ),
            TextField(
              controller: ipBox,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Other device IP'),
            ),
            TextField(
              controller: pinBox,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Other device PIN'),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: share.sending ? null : () => choose(FileType.media),
              icon: const Icon(Icons.photo_library),
              label: const Text('Send photos and videos'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: share.sending ? null : () => choose(FileType.any),
              icon: const Icon(Icons.insert_drive_file),
              label: const Text('Send any file'),
            ),
            const SizedBox(height: 16),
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

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.smartphone),
          title: const Text('This device'),
          subtitle: Text(Platform.operatingSystem),
        ),
        const ListTile(
          leading: Icon(Icons.lock_open),
          title: Text('Security'),
          subtitle: Text('Transfers are not encrypted. Use your home Wi-Fi only.'),
        ),
      ],
    );
  }
}

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.path, required this.name});
  final String path;
  final String name;
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  final player = Player();
  late final controller = VideoController(player);

  @override
  void initState() {
    super.initState();
    player.open(Media(widget.path));
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: Center(child: Video(controller: controller)),
    );
  }
}
