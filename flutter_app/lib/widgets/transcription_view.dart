import 'package:flutter/material.dart';
import '../models/audio_event.dart';
import '../services/feedback_service.dart';
import 'package:provider/provider.dart';

class TranscriptionView extends StatelessWidget {
  final List<AudioEvent> events;
  final double textSize;
  final bool highContrast;

  const TranscriptionView({
    Key? key,
    required this.events,
    required this.textSize,
    required this.highContrast,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final feedbackService = Provider.of<FeedbackService>(context, listen: false);
    
    // Filter for speech events only for transcription
    final speechEvents = events.where((e) => e.type == 'speech').toList();
    
    if (speechEvents.isEmpty) {
      return const Center(
        child: Text(
          'No transcriptions yet.\nWaiting for speech...',
          textAlign: TextAlign.center,
        ),
      );
    }
    
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: speechEvents.length,
      reverse: true, // Most recent at the top
      itemBuilder: (context, index) {
        final event = speechEvents[index];
        final color = feedbackService.getColorForEvent(event);
        
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Card(
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Timestamp and confidence
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatTimestamp(event.timestamp),
                        style: TextStyle(
                          fontSize: textSize * 0.7,
                          color: highContrast ? Colors.white : Colors.grey[600],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: color.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${(event.confidence * 100).toInt()}%',
                          style: TextStyle(
                            fontSize: textSize * 0.7,
                            color: highContrast ? Colors.white : color,
                          ),
                        ),
                      ),
                    ],
                  ),
                  
                  const SizedBox(height: 8),
                  
                  // Transcription text
                  Text(
                    event.message,
                    style: TextStyle(
                      fontSize: textSize,
                      fontWeight: FontWeight.w500,
                      color: highContrast ? Colors.white : Colors.black87,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
  
  String _formatTimestamp(String timestamp) {
    try {
      final dateTime = DateTime.parse(timestamp);
      return '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}:${dateTime.second.toString().padLeft(2, '0')}';
    } catch (e) {
      return timestamp;
    }
  }
}
