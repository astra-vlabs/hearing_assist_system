import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/audio_event.dart';
import '../services/feedback_service.dart';

class AlertIndicator extends StatefulWidget {
  final AudioEvent event;
  final VoidCallback? onDismiss;

  const AlertIndicator({Key? key, required this.event, this.onDismiss}) : super(key: key);

  @override
  State<AlertIndicator> createState() => _AlertIndicatorState();
}

class _AlertIndicatorState extends State<AlertIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  )..repeat(reverse: true);

  late final Animation<double> _opacity =
      Tween<double>(begin: 1.0, end: 0.3).animate(
    CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut),
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final feedback = context.read<FeedbackService>();
    final color = feedback.getColorForEvent(widget.event);
    final icon = feedback.getIconForEvent(widget.event);

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) => Container(
        width: double.infinity,
        color: color.withOpacity(_opacity.value * 0.85),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        child: Row(
          children: [
            Icon(icon, color: Colors.white, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.event.type.toUpperCase(),
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16),
                  ),
                  Text(widget.event.message,
                      style: const TextStyle(color: Colors.white, fontSize: 14)),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, color: Colors.white),
              onPressed: widget.onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}
