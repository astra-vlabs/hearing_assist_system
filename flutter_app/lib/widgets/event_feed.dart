import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/audio_event.dart';
import '../services/feedback_service.dart';

class EventFeed extends StatelessWidget {
  final List<AudioEvent> events;
  final double textSize;
  final bool highContrast;

  const EventFeed({
    Key? key,
    required this.events,
    required this.textSize,
    required this.highContrast,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    // Filter out background_noise from the visual feed (too noisy)
    final visible = events.where((e) => e.type != 'background_noise').toList();

    if (visible.isEmpty) {
      return const Center(
        child: Text(
          'Listening for sounds…\nConnect to the SoundBridge server to begin.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: visible.length,
      reverse: true,
      itemBuilder: (context, index) {
        final event = visible[index];
        return event.type == 'speech'
            ? _SpeechCard(event: event, textSize: textSize, highContrast: highContrast)
            : _EventChip(event: event, textSize: textSize);
      },
    );
  }
}

class _SpeechCard extends StatelessWidget {
  const _SpeechCard({
    required this.event,
    required this.textSize,
    required this.highContrast,
  });

  final AudioEvent event;
  final double textSize;
  final bool highContrast;

  @override
  Widget build(BuildContext context) {
    final feedback = context.read<FeedbackService>();
    final color = feedback.getColorForEvent(event);
    final small = textSize * 0.65;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_fmtTime(event.timestamp),
                    style: TextStyle(fontSize: small, color: Colors.grey[600])),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text('${(event.confidence * 100).toInt()}%',
                      style: TextStyle(fontSize: small, color: color)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              event.message,
              style: TextStyle(
                fontSize: textSize,
                fontWeight: FontWeight.w500,
                color: highContrast ? null : Colors.black87,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EventChip extends StatelessWidget {
  const _EventChip({required this.event, required this.textSize});

  final AudioEvent event;
  final double textSize;

  @override
  Widget build(BuildContext context) {
    final feedback = context.read<FeedbackService>();
    final color = feedback.getColorForEvent(event);
    final icon = feedback.getIconForEvent(event);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Text(
            _fmtTime(event.timestamp),
            style: TextStyle(fontSize: textSize * 0.65, color: Colors.grey),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              event.message,
              style: TextStyle(fontSize: textSize * 0.85, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

String _fmtTime(String ts) {
  try {
    final dt = DateTime.parse(ts);
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';
  } catch (_) {
    return ts;
  }
}
