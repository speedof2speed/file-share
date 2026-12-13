// Sending, receiving, finding devices and history.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

const port = 8080;
const findPort = 8081;

class Item {
  Item(this.name, this.path, this.sent, this.time);
  final String name;
  final String path;
  final bool sent;
  final DateTime time;

  Map<String, dynamic> toJson() =>
      {'name': name, 'path': path, 'sent': sent, 'time': time.toIso8601String()};

  static Item fromJson(Map<String, dynamic> j) => Item(j['name'] as String,
      j['path'] as String, j['sent'] as bool, DateTime.parse(j['time'] as String));
}

class Sharer extends ChangeNotifier {
  String pin = newPin();
  String status = '';
  bool receiving = false; // files are accepted only on the Receive screen
  bool sending = false;
  List<String> myIps = [];
  String? serverError;
  final nearby = <String, String>{}; // IP address -> device type
  final history = <Item>[];
  int wrongTries = 0;
  RawDatagramSocket? finder;

  static String newPin() => (100000 + Random.secure().nextInt(900000)).toString();

  void show(String text) {
    status = text;
    notifyListeners();
  }

  Future<void> start() async {
    await loadHistory();
    try {
      final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
      server.listen(handle);
    } catch (e) {
      serverError = 'Cannot receive: $e';
    }
    try {
      final socket =
          await RawDatagramSocket.bind(InternetAddress.anyIPv4, findPort);
      finder = socket;
      socket.broadcastEnabled = true;
      socket.listen(heard, onError: (_) {});
    } catch (_) {
      // Finding is optional. Typing the IP address still works.
    }
    notifyListeners();
  }

  // ---------- History ----------
  Future<File> historyFile() async => File(
      '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}history.json');

  Future<void> loadHistory() async {
    try {
      final list = jsonDecode(await (await historyFile()).readAsString()) as List;
      history.addAll(list.map((e) => Item.fromJson(e as Map<String, dynamic>)));
    } catch (_) {
      // No history yet
    }
  }

  Future<void> addHistory(Item item) async {
    history.insert(0, item);
    notifyListeners();
    try {
      await (await historyFile()).writeAsString(jsonEncode(history));
    } catch (_) {}
  }

  Future<void> clearHistory() async {
    history.clear();
    notifyListeners();
    try {
      await (await historyFile()).delete();
    } catch (_) {}
  }

  // ---------- Find nearby devices ----------
  Future<void> readMyIps() async {
    try {
      final nets = await NetworkInterface.list(type: InternetAddressType.IPv4);
      // Skip mobile data and VPN: the other device cannot reach those
      final mobile = RegExp(r'^(rmnet|ccmni|pdp|v4-|tun|utun|dummy|ipsec|clat)');
      myIps = [
        for (final n in nets)
          if (!mobile.hasMatch(n.name))
            for (final a in n.addresses) a.address
      ];
    } catch (_) {
      myIps = [];
    }
    notifyListeners();
  }

  Future<void> search() async {
    await readMyIps();
    final targets = {'255.255.255.255'};
    for (final ip in myIps) {
      targets.add('${ip.substring(0, ip.lastIndexOf('.'))}.255');
    }
    for (final target in targets) {
      tell(target, 'WHO');
    }
  }

  void tell(String ip, String word) {
    try {
      finder?.send(utf8.encode('FILESHARE|$word|${Platform.operatingSystem}'),
          InternetAddress(ip), findPort);
    } catch (_) {}
  }

  // A receiver calls this, so it is found even if it misses the question
  Future<void> announce() async {
    await readMyIps();
    tell('255.255.255.255', 'HERE');
    for (final ip in myIps) {
      tell('${ip.substring(0, ip.lastIndexOf('.'))}.255', 'HERE');
    }
  }

  void heard(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final packet = finder?.receive();
    if (packet == null) return;
    final ip = packet.address.address;
    final parts = utf8.decode(packet.data, allowMalformed: true).split('|');
    if (parts.length != 3 || parts[0] != 'FILESHARE' || myIps.contains(ip)) {
      return;
    }
    if (parts[1] == 'WHO' && receiving) tell(ip, 'HERE');
    if (parts[1] == 'HERE' && nearby[ip] != parts[2]) {
      nearby[ip] = parts[2];
      notifyListeners();
    }
  }

  // ---------- Receive ----------
  Future<void> handle(HttpRequest request) async {
    final response = request.response;
    File? file;
    try {
      // Browser page, for devices without the app
      if (request.method == 'GET' && request.uri.path == '/') {
        response.headers.contentType = ContentType.html;
        response.write(webPage);
      } else if (request.method == 'POST' && request.uri.path == '/upload') {
        if (!receiving || request.uri.queryParameters['pin'] != pin) {
          // Change the PIN after 5 wrong tries, to stop guessing
          if (receiving && ++wrongTries >= 5) {
            wrongTries = 0;
            pin = newPin();
            notifyListeners();
          }
          await request.drain<void>();
          response.statusCode = HttpStatus.forbidden;
          response.write('Wrong PIN, or Receive is not open');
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
          final name = file.uri.pathSegments.last;
          await addHistory(Item(name, file.path, false, DateTime.now()));
          show('Received $name');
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
  Future<void> send(List<String> paths, String host, String code) async {
    sending = true;
    show('Connecting...');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      for (final path in paths) {
        final file = File(path);
        final name = file.uri.pathSegments.last;
        final size = await file.length();
        final request = await client.postUrl(Uri(
          scheme: 'http',
          host: host,
          port: port,
          path: '/upload',
          queryParameters: {'pin': code, 'name': name},
        ));
        request.contentLength = size;
        var sent = 0;
        var shown = -1;
        await request.addStream(file.openRead().map((chunk) {
          sent += chunk.length;
          final percent = size == 0 ? 100 : sent * 100 ~/ size;
          if (percent != shown) {
            shown = percent;
            show('Sending $name: $percent%');
          }
          return chunk;
        }));
        final response = await request.close();
        await response.drain<void>();
        if (response.statusCode == HttpStatus.forbidden) {
          throw 'Wrong PIN, or Receive is not open';
        }
        if (response.statusCode != HttpStatus.ok) {
          throw 'Error ${response.statusCode}';
        }
        await addHistory(Item(name, path, true, DateTime.now()));
      }
      show('All files sent');
    } catch (e) {
      show('Send failed: $e');
    } finally {
      client.close();
      sending = false;
      notifyListeners();
    }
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
