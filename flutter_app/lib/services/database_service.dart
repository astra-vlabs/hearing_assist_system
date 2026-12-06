import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/audio_event.dart';
import '../models/conversation.dart';

class DatabaseService {
  static Database? _db;

  Future<Database> get db async {
    _db ??= await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dbPath = join(await getDatabasesPath(), 'soundbridge.db');
    return openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE conversations (
            id         INTEGER PRIMARY KEY AUTOINCREMENT,
            title      TEXT NOT NULL,
            started_at TEXT NOT NULL,
            ended_at   TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE entries (
            id              INTEGER PRIMARY KEY AUTOINCREMENT,
            conversation_id INTEGER NOT NULL,
            event_id        TEXT NOT NULL,
            type            TEXT NOT NULL,
            message         TEXT NOT NULL,
            urgency         TEXT NOT NULL,
            confidence      REAL NOT NULL,
            timestamp       TEXT NOT NULL,
            FOREIGN KEY (conversation_id) REFERENCES conversations(id)
          )
        ''');
      },
    );
  }

  // ------------------------------------------------------------------
  // Conversations
  // ------------------------------------------------------------------

  Future<int> createConversation(String title) async {
    if (kIsWeb) return -1;
    final database = await db;
    return database.insert('conversations', {
      'title': title,
      'started_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> endConversation(int id) async {
    if (kIsWeb) return;
    final database = await db;
    await database.update(
      'conversations',
      {'ended_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<Conversation>> getConversations() async {
    if (kIsWeb) return [];
    final database = await db;
    final rows = await database.rawQuery('''
      SELECT c.*, COUNT(e.id) AS entry_count
      FROM conversations c
      LEFT JOIN entries e ON e.conversation_id = c.id
      GROUP BY c.id
      ORDER BY c.started_at DESC
    ''');
    return rows.map((row) {
      final count = row['entry_count'] as int? ?? 0;
      return Conversation.fromMap(Map<String, dynamic>.from(row), entryCount: count);
    }).toList();
  }

  Future<void> deleteConversation(int id) async {
    if (kIsWeb) return;
    final database = await db;
    await database.delete('entries', where: 'conversation_id = ?', whereArgs: [id]);
    await database.delete('conversations', where: 'id = ?', whereArgs: [id]);
  }

  // ------------------------------------------------------------------
  // Entries
  // ------------------------------------------------------------------

  Future<void> saveEvent(int conversationId, AudioEvent event) async {
    if (kIsWeb) return;
    final database = await db;
    await database.insert('entries', {
      'conversation_id': conversationId,
      'event_id': event.eventId,
      'type': event.type,
      'message': event.message,
      'urgency': event.urgency,
      'confidence': event.confidence,
      'timestamp': event.timestamp,
    });
  }

  Future<List<ConversationEntry>> getEntries(int conversationId) async {
    if (kIsWeb) return [];
    final database = await db;
    final rows = await database.query(
      'entries',
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
      orderBy: 'timestamp ASC',
    );
    return rows.map(ConversationEntry.fromMap).toList();
  }

  // ------------------------------------------------------------------
  // Export helpers (pure Dart — web-safe)
  // ------------------------------------------------------------------

  String exportToTxt(Conversation conv, List<ConversationEntry> entries) {
    final buf = StringBuffer();
    buf.writeln('SoundBridge AI — Conversation Export');
    buf.writeln('Title    : ${conv.title}');
    buf.writeln('Started  : ${conv.startedAt.toLocal()}');
    if (conv.endedAt != null) buf.writeln('Ended    : ${conv.endedAt!.toLocal()}');
    buf.writeln('Entries  : ${entries.length}');
    buf.writeln('=' * 60);
    buf.writeln();
    for (final e in entries) {
      final time = _fmtTime(e.timestamp);
      if (e.type == 'speech') {
        buf.writeln('[$time] ${e.message}');
      } else {
        buf.writeln('[$time] (${e.type.toUpperCase()}) ${e.message}');
      }
    }
    return buf.toString();
  }

  String exportToSrt(List<ConversationEntry> entries) {
    final buf = StringBuffer();
    int idx = 1;
    for (final e in entries) {
      final start = e.timestamp;
      final end = start.add(const Duration(seconds: 3));
      buf.writeln(idx++);
      buf.writeln('${_srtTs(start)} --> ${_srtTs(end)}');
      buf.writeln(e.message);
      buf.writeln();
    }
    return buf.toString();
  }

  String _fmtTime(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';

  String _srtTs(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')},000';
}
