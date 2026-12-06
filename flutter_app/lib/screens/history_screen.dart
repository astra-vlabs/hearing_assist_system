import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/conversation.dart';
import '../services/api_service.dart';
import '../services/database_service.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Conversation> _conversations = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    // Capture services before any await
    final api = context.read<ApiService>();
    final db = context.read<DatabaseService>();
    try {
      final list = kIsWeb
          ? await api.getServerConversations()
          : await db.getConversations();
      if (mounted) setState(() { _conversations = list; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<List<ConversationEntry>> _loadEntries(Conversation conv) {
    if (kIsWeb) {
      return context.read<ApiService>().getServerConversationEvents(conv.id);
    }
    return context.read<DatabaseService>().getEntries(conv.id);
  }

  Future<void> _delete(Conversation conv) async {
    // Capture services before the dialog await
    final api = context.read<ApiService>();
    final db = context.read<DatabaseService>();

    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete conversation?'),
        content: Text('Delete "${conv.title}"? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    if (kIsWeb) {
      await api.deleteServerConversation(conv.id);
    } else {
      await db.deleteConversation(conv.id);
    }
    await _load();
  }

  Future<void> _export(Conversation conv) async {
    // Capture services and messenger before any async gap
    final api = context.read<ApiService>();
    final db = context.read<DatabaseService>();
    final messenger = ScaffoldMessenger.of(context);

    final format = await showDialog<String>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('Export as…'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'txt'),
            child: const ListTile(
                leading: Icon(Icons.text_snippet_outlined), title: Text('Plain text (.txt)')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'srt'),
            child: const ListTile(
                leading: Icon(Icons.subtitles_outlined), title: Text('Subtitles (.srt)')),
          ),
          if (!kIsWeb)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'pdf'),
              child: const ListTile(
                  leading: Icon(Icons.picture_as_pdf_outlined),
                  title: Text('PDF document (.pdf)')),
            ),
        ],
      ),
    );
    if (format == null || !mounted) return;

    if (kIsWeb) {
      final url = api.exportUrl(conv.id, format);
      final uri = Uri.parse(url);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      } else {
        messenger.showSnackBar(SnackBar(content: Text('Could not open: $url')));
      }
      return;
    }

    // Android — generate locally
    final entries = await db.getEntries(conv.id);
    if (format == 'pdf') {
      await _exportPdf(conv, entries);
    } else {
      final content =
          format == 'srt' ? db.exportToSrt(entries) : db.exportToTxt(conv, entries);
      await _shareText(content, '${_safeFilename(conv.title)}.$format');
    }
  }

  Future<void> _shareText(String content, String filename) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsString(content);
    await Share.shareXFiles([XFile(file.path)], subject: filename);
  }

  Future<void> _exportPdf(Conversation conv, List<ConversationEntry> entries) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        header: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(conv.title,
                style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
            pw.Text('${conv.startedAt.toLocal()}',
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600)),
            pw.Divider(),
          ],
        ),
        build: (ctx) => entries.map((e) {
          final ts = e.timestamp.toLocal();
          final time =
              '${ts.hour.toString().padLeft(2, '0')}:${ts.minute.toString().padLeft(2, '0')}';
          final prefix =
              e.type == 'speech' ? '[$time]' : '[$time] (${e.type.toUpperCase()})';
          return pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 6),
            child: pw.RichText(
              text: pw.TextSpan(children: [
                pw.TextSpan(
                    text: '$prefix ',
                    style: const pw.TextStyle(color: PdfColors.grey700, fontSize: 10)),
                pw.TextSpan(text: e.message, style: const pw.TextStyle(fontSize: 11)),
              ]),
            ),
          );
        }).toList(),
      ),
    );
    // Save to temp file and share via share_plus (no 'printing' package needed)
    final bytes = await doc.save();
    final dir = await getTemporaryDirectory();
    final filename = '${_safeFilename(conv.title)}.pdf';
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes);
    await Share.shareXFiles([XFile(file.path, mimeType: 'application/pdf')],
        subject: filename);
  }

  String _safeFilename(String name) =>
      name.replaceAll(RegExp(r'[^\w\s-]'), '').replaceAll(' ', '_');

  String _fmtDuration(Duration? d) {
    if (d == null) return 'ongoing';
    return '${d.inMinutes}m ${d.inSeconds % 60}s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Conversation History'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load, tooltip: 'Refresh'),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 12),
              Text('Failed to load history:\n$_error',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 16),
              ElevatedButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    if (_conversations.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.history, size: 64, color: Colors.grey),
              const SizedBox(height: 16),
              Text(
                kIsWeb
                    ? 'No conversations recorded on the server yet.\nConnect the Python Listener to start capturing sessions.'
                    : 'No saved conversations yet.\nConversations are recorded automatically while connected.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _conversations.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final conv = _conversations[i];
        final date = conv.startedAt.toLocal();
        final dateStr =
            '${date.day}/${date.month}/${date.year}  '
            '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
        return ListTile(
          leading: const Icon(Icons.chat_bubble_outline),
          title: Text(conv.title),
          subtitle: Text(
            '$dateStr · ${conv.entryCount} events · ${_fmtDuration(conv.duration)}',
            style: const TextStyle(fontSize: 12),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.share_outlined),
                tooltip: 'Export',
                onPressed: () => _export(conv),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Delete',
                onPressed: () => _delete(conv),
              ),
            ],
          ),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => _ConversationDetailScreen(
                conv: conv,
                loadEntries: () => _loadEntries(conv),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------

class _ConversationDetailScreen extends StatefulWidget {
  const _ConversationDetailScreen({
    required this.conv,
    required this.loadEntries,
  });

  final Conversation conv;
  final Future<List<ConversationEntry>> Function() loadEntries;

  @override
  State<_ConversationDetailScreen> createState() =>
      _ConversationDetailScreenState();
}

class _ConversationDetailScreenState extends State<_ConversationDetailScreen> {
  List<ConversationEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    widget.loadEntries().then((list) {
      if (mounted) setState(() { _entries = list; _loading = false; });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.conv.title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
              ? const Center(child: Text('No entries in this conversation.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _entries.length,
                  itemBuilder: (context, i) {
                    final e = _entries[i];
                    final ts = e.timestamp.toLocal();
                    final time =
                        '${ts.hour.toString().padLeft(2, '0')}:${ts.minute.toString().padLeft(2, '0')}:${ts.second.toString().padLeft(2, '0')}';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(time,
                              style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          const SizedBox(width: 8),
                          if (e.type != 'speech') ...[
                            Chip(
                              label: Text(e.type.toUpperCase(),
                                  style: const TextStyle(fontSize: 10)),
                              padding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(child: Text(e.message)),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}
