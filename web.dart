// YouTube tab, and downloading from direct file links.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'share.dart';

const youtubeHome = 'https://m.youtube.com';

WebViewController? _youtube; // kept, so the page stays when you change tabs

WebViewController youtube() => _youtube ??= WebViewController()
  ..setJavaScriptMode(JavaScriptMode.unrestricted)
  ..setNavigationDelegate(NavigationDelegate(
    // Stay in the app: ignore links that try to open other apps
    onNavigationRequest: (request) => request.url.startsWith('http')
        ? NavigationDecision.navigate
        : NavigationDecision.prevent,
  ))
  ..loadRequest(Uri.parse(youtubeHome));

class YouTubeView extends StatelessWidget {
  const YouTubeView({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid && !Platform.isIOS) {
      return Center(
        child: FilledButton(
          onPressed: () => launchUrl(Uri.parse('https://www.youtube.com')),
          child: const Text('Open YouTube in browser'),
        ),
      );
    }
    final web = youtube();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop && await web.canGoBack()) await web.goBack();
      },
      child: Column(children: [
        Row(children: [
          IconButton(icon: const Icon(Icons.arrow_back), onPressed: web.goBack),
          IconButton(
              icon: const Icon(Icons.home),
              onPressed: () => web.loadRequest(Uri.parse(youtubeHome))),
          IconButton(icon: const Icon(Icons.refresh), onPressed: web.reload),
        ]),
        Expanded(child: WebViewWidget(controller: web)),
      ]),
    );
  }
}

class DownloadPage extends StatefulWidget {
  const DownloadPage({super.key, required this.share});
  final Sharer share;
  @override
  State<DownloadPage> createState() => _DownloadPageState();
}

class _DownloadPageState extends State<DownloadPage> {
  final linkBox = TextEditingController();
  String status = '';
  bool busy = false;

  @override
  void dispose() {
    linkBox.dispose();
    super.dispose();
  }

  void show(String text) {
    if (mounted) setState(() => status = text);
  }

  Future<void> download() async {
    final url = Uri.tryParse(linkBox.text.trim());
    if (url == null || !url.scheme.startsWith('http') || url.host.isEmpty) {
      show('Paste a full link that starts with https://');
      return;
    }
    if (url.host.contains('youtube.') || url.host.endsWith('youtu.be')) {
      show('YouTube videos cannot be downloaded');
      return;
    }
    setState(() => busy = true);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    File? file;
    try {
      final response = await (await client.getUrl(url)).close();
      if (response.statusCode != HttpStatus.ok) throw 'Error ${response.statusCode}';
      final type = response.headers.contentType?.primaryType;
      if (type == 'text') throw 'This is a web page, not a file link';
      final name = url.pathSegments.isEmpty ? '' : url.pathSegments.last;
      file = await widget.share.freeFile(name.isEmpty ? 'download' : name);
      final sink = file.openWrite();
      var got = 0;
      var shown = -1;
      try {
        await sink.addStream(response.map((chunk) {
          got += chunk.length;
          final total = response.contentLength;
          final step = total > 0 ? got * 100 ~/ total : got ~/ (1024 * 1024);
          if (step != shown) {
            shown = step;
            show('Downloading: $step${total > 0 ? '%' : ' MB'}');
          }
          return chunk;
        }));
      } finally {
        await sink.close();
      }
      final saved = file.uri.pathSegments.last;
      await widget.share.addHistory(Item(saved, file.path, false, DateTime.now()));
      show('Saved $saved. See Transfer > History.');
    } catch (e) {
      if (file != null && await file.exists()) await file.delete();
      show('Download failed: $e');
    } finally {
      client.close();
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Download from link')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('For direct file links you have permission to save.'),
          TextField(
            controller: linkBox,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Link to a video or music file'),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: busy ? null : download,
            icon: const Icon(Icons.download),
            label: const Text('Download'),
          ),
          const SizedBox(height: 16),
          Text(status),
        ],
      ),
    );
  }
}
