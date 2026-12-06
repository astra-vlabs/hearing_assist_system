class AudioEvent {
  final String eventId;
  final String timestamp;
  final String type;
  final String message;
  final String urgency;
  final double confidence;
  final String? receivedAt;

  const AudioEvent({
    required this.eventId,
    required this.timestamp,
    required this.type,
    required this.message,
    required this.urgency,
    required this.confidence,
    this.receivedAt,
  });

  factory AudioEvent.fromJson(Map<String, dynamic> json) {
    return AudioEvent(
      eventId: json['event_id'] as String,
      timestamp: json['timestamp'] as String,
      type: json['type'] as String,
      message: json['message'] as String,
      urgency: json['urgency'] as String,
      confidence: (json['confidence'] as num).toDouble(),
      receivedAt: json['received_at'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'event_id': eventId,
        'timestamp': timestamp,
        'type': type,
        'message': message,
        'urgency': urgency,
        'confidence': confidence,
        if (receivedAt != null) 'received_at': receivedAt,
      };
}
