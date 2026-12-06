class Conversation {
  final int id;
  final String title;
  final DateTime startedAt;
  final DateTime? endedAt;
  final int entryCount;

  const Conversation({
    required this.id,
    required this.title,
    required this.startedAt,
    this.endedAt,
    this.entryCount = 0,
  });

  // From local SQLite row
  factory Conversation.fromMap(Map<String, dynamic> map, {int entryCount = 0}) {
    return Conversation(
      id: map['id'] as int,
      title: map['title'] as String,
      startedAt: DateTime.parse(map['started_at'] as String),
      endedAt: map['ended_at'] != null ? DateTime.parse(map['ended_at'] as String) : null,
      entryCount: entryCount,
    );
  }

  // From Flask API JSON
  factory Conversation.fromJson(Map<String, dynamic> json) {
    final startedAt = DateTime.parse(json['started_at'] as String);
    final date = startedAt.toLocal();
    final title =
        'Session ${date.day}/${date.month} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    return Conversation(
      id: json['id'] as int,
      title: title,
      startedAt: startedAt,
      endedAt: json['ended_at'] != null ? DateTime.parse(json['ended_at'] as String) : null,
      entryCount: (json['event_count'] as num?)?.toInt() ?? 0,
    );
  }

  Duration? get duration {
    if (endedAt == null) return null;
    return endedAt!.difference(startedAt);
  }
}

class ConversationEntry {
  final int id;
  final int conversationId;
  final String eventId;
  final String type;
  final String message;
  final String urgency;
  final double confidence;
  final DateTime timestamp;

  const ConversationEntry({
    required this.id,
    required this.conversationId,
    required this.eventId,
    required this.type,
    required this.message,
    required this.urgency,
    required this.confidence,
    required this.timestamp,
  });

  // From local SQLite row
  factory ConversationEntry.fromMap(Map<String, dynamic> map) {
    return ConversationEntry(
      id: map['id'] as int,
      conversationId: map['conversation_id'] as int,
      eventId: map['event_id'] as String,
      type: map['type'] as String,
      message: map['message'] as String,
      urgency: map['urgency'] as String,
      confidence: (map['confidence'] as num).toDouble(),
      timestamp: DateTime.parse(map['timestamp'] as String),
    );
  }

  // From Flask API JSON
  factory ConversationEntry.fromJson(Map<String, dynamic> json) {
    return ConversationEntry(
      id: json['id'] as int,
      conversationId: json['conversation_id'] as int,
      eventId: json['event_id'] as String,
      type: json['type'] as String,
      message: json['message'] as String,
      urgency: json['urgency'] as String,
      confidence: (json['confidence'] as num).toDouble(),
      timestamp: DateTime.parse(json['timestamp'] as String),
    );
  }
}
