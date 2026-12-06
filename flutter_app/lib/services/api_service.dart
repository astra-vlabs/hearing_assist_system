import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';
import '../models/audio_event.dart';
import '../models/conversation.dart';

class ApiService {
  final AppConfig _config;
  String get baseUrl => 'http://${_config.apiHost}:${_config.apiPort}';

  ApiService(this._config);

  // ---------------------------------------------------------------------------
  // Status & events
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> getStatus() async {
    try {
      final resp = await http
          .get(Uri.parse('$baseUrl/api/status'))
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) return json.decode(resp.body);
      return {'status': 'error', 'code': resp.statusCode};
    } catch (e) {
      debugPrint('getStatus error: $e');
      return {'status': 'offline', 'error': e.toString()};
    }
  }

  Future<List<AudioEvent>> getRecentEvents({int limit = 20, String? type}) async {
    try {
      final params = <String, String>{'limit': '$limit'};
      if (type != null) params['type'] = type;
      final uri =
          Uri.parse('$baseUrl/api/recent_events').replace(queryParameters: params);
      final resp = await http.get(uri).timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) {
        final body = json.decode(resp.body) as Map<String, dynamic>;
        final events = body['events'] as List<dynamic>;
        return events
            .map((e) => AudioEvent.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
    } catch (e) {
      debugPrint('getRecentEvents error: $e');
    }
    return [];
  }

  Future<bool> testConnection() async {
    try {
      final resp =
          await http.get(Uri.parse(baseUrl)).timeout(const Duration(seconds: 3));
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Server-side conversation history
  // ---------------------------------------------------------------------------

  Future<List<Conversation>> getServerConversations() async {
    try {
      final resp = await http
          .get(Uri.parse('$baseUrl/api/conversations'))
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) {
        final list = json.decode(resp.body) as List<dynamic>;
        return list
            .map((e) => Conversation.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
    } catch (e) {
      debugPrint('getServerConversations error: $e');
    }
    return [];
  }

  Future<List<ConversationEntry>> getServerConversationEvents(int convId) async {
    try {
      final resp = await http
          .get(Uri.parse('$baseUrl/api/conversations/$convId/events'))
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) {
        final list = json.decode(resp.body) as List<dynamic>;
        return list
            .map((e) => ConversationEntry.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
    } catch (e) {
      debugPrint('getServerConversationEvents error: $e');
    }
    return [];
  }

  Future<bool> deleteServerConversation(int convId) async {
    try {
      final resp = await http
          .delete(Uri.parse('$baseUrl/api/conversations/$convId'))
          .timeout(const Duration(seconds: 5));
      return resp.statusCode == 200;
    } catch (e) {
      debugPrint('deleteServerConversation error: $e');
      return false;
    }
  }

  /// Returns the URL to open in the browser for direct download.
  String exportUrl(int convId, String format) =>
      '$baseUrl/api/conversations/$convId/export/$format';
}
