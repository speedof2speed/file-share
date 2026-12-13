import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

const port = 8080;

void main() => runApp(const MaterialApp(title: 'File Share', home: Home()));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final ipBox = TextEditingController();
  final pinBox = TextEditingController();
  String pin = newPin();
  String myAddress = 'Starting...';
  String status = '';
  bool sending = false;
  int wrongTries = 0;
  HttpServer? server;
  final received = <File>[];

  static String newPin() => (100000 + Random.secure().nextInt(900000)).toString();

  @override
  void initState() {
    super.initState();
    startReceiving();
  }

  @override
  void dispose() {
    server?.close(force: true);
    ipBox.dispose();
    pinBox.dispose();
    super.dispose();
  }

  void show(String text) {
    if (mounted) setState(() => status = text);
  }

  // ---------- Receive ----------
  Future<void> startReceiving() async {
    try {
      server = await HttpServer.bind(InternetAddress.anyIPv4, port);
      final nets = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final ips = [for (final n in nets) for (final a in n.addresses) a.address];
      if (mounted) {
        setState(() => myAddress = ips.isEmpty ? 'Connect to Wi-Fi' : ips.join('\n'));
      }
      server!.listen(handle);
    } catch (e) {
      if (mounted) setState(() => myAddress = 'Cannot receive: $e');
    }
  }

  Future<void> handle(HttpRequest request) async {
    final response = request.response;
    File? file;
    try {
      // Browser page, for devices without the app
      if (request.method == 'GET' && request.uri.path == '/') {
        response.headers.contentType = ContentType.html;
        response.write(webPage);
      } else if (request.method == 'POST' && request.uri.path == '/upload') {
        if (request.uri.queryParameters['pin'] != pin) {
          // Change the PIN after 5 wrong tries, to stop guessing
          if (++wrongTries >= 5) {
            wrongTries = 0;
            if (mounted) setState(() => pin = newPin());
          }
          await request.drain<void>();
          response.statusCode = HttpStatus.forbidden;
          response.write('Wrong PIN');
        } else {
          wrongTries = 0;
          file = await freeFile(request.uri.queryParameters['name'] ?? 'file');
          show('Receiving...');
          final sink = file.openWrite();
          try {
            await sink.addStream(request);
          } finally {
            await sink.close();
          }
          if (request.contentLength >= 0 &&
              await file.length() != request.contentLength) {
            throw const FileSystemException('File is incomplete');
          }
          if (mounted) setState(() => received.insert(0, file!));
          show('Received ${file.uri.pathSegments.last}');
          response.write('OK');
        }
      } else {
        response.statusCode = HttpStatus.notFound;
      }
    } catch (e) {
      if (file != null && await file.exists()) await file.delete();
      response.statusCode = HttpStatus.internalServerError;
      show('Receive failed: $e');
    }
    await response.close();
  }

  // Safe file name that does not overwrite an existing file
  Future<File> freeFile(String name) async {
    final dir = (Platform.isWindows ? await getDownloadsDirectory() : null) ??
        await getApplicationDocumentsDirectory();
    var clean = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
    if (clean.replaceAll('.', '').trim().isEmpty) clean = 'file';
    var file = File('${dir.path}${Platform.pathSeparator}$clean');
    for (var i = 1; await file.exists(); i++) {
      file = File('${dir.path}${Platform.pathSeparator}${i}_$clean');
    }
    return file;
  }

  // ---------- Send ----------
  Future<void> send() async {
    final host = ipBox.text.trim();
    final code = pinBox.text.trim();
    if (host.isEmpty || code.isEmpty) {
      show('Type the other device IP and PIN first');
      return;
    }
    final picked = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (picked == null) return;

    setState(() => sending = true);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      for (final item in picked.files) {
        final file = File(item.path!);
        final size = await file.length();
        final request = await client.postUrl(Uri(
          scheme: 'http',
          host: host,
          port: port,
          path: '/upload',
          queryParameters: {'pin': code, 'name': item.name},
        ));
        request.contentLength = size;
        var sent = 0;
        var shown = -1;
        await request.addStream(file.openRead().map((chunk) {
          sent += chunk.length;
          final percent = size == 0 ? 100 : sent * 100 ~/ size;
          if (percent != shown) {
            shown = percent;
            show('Sending ${item.name}: $percent%');
          }
          return chunk;
        }));
        final response = await request.close();
        await response.drain<void>();
        if (response.statusCode == HttpStatus.forbidden) {
          throw 'Wrong PIN';
        }
        if (response.statusCode != HttpStatus.ok) {
          throw 'Error ${response.statusCode}';
        }
      }
      show('All files sent');
    } catch (e) {
      show('Send failed: $e');
    } finally {
      client.close();
      if (mounted) setState(() => sending = false);
    }
  }

  // ---------- Screen ----------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('File Share')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('To receive: give these to the sender'),
          SelectableText('IP:\n$myAddress', style: const TextStyle(fontSize: 20)),
          SelectableText('PIN: $pin', style: const TextStyle(fontSize: 28)),
          const Divider(height: 32),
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
          FilledButton(
            onPressed: sending ? null : send,
            child: const Text('Choose files and send'),
          ),
          const SizedBox(height: 16),
          Text(status),
          for (final file in received)
            Builder(
              builder: (tileContext) => ListTile(
                title: Text(file.uri.pathSegments.last),
                trailing: const Icon(Icons.share),
                onTap: () {
                  // iPad needs the position of the tapped row
                  final box = tileContext.findRenderObject() as RenderBox;
                  SharePlus.instance.share(ShareParams(
                    files: [XFile(file.path)],
                    sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
                  ));
                },
              ),
            ),
        ],
      ),
    );
  }
}

const webPage = r'''
<!doctype html>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Send files</title>
<body style="font-family:sans-serif;padding:16px">
<h2>Send files to this device</h2>
<p><input id="pin" inputmode="numeric" placeholder="PIN"></p>
<p><input id="files" type="file" multiple></p>
<button onclick="send()">Send</button>
<p id="msg"></p>
<script>
async function send() {
  const msg = document.getElementById('msg');
  const pin = encodeURIComponent(document.getElementById('pin').value);
  try {
    for (const f of document.getElementById('files').files) {
      msg.textContent = 'Sending ' + f.name;
      const url = '/upload?pin=' + pin + '&name=' + encodeURIComponent(f.name);
      const r = await fetch(url, { method: 'POST', body: f });
      if (!r.ok) throw new Error(await r.text() || r.status);
    }
    msg.textContent = 'Done';
  } catch (e) {
    msg.textContent = 'Failed: ' + e.message;
  }
}
</script>
''';
