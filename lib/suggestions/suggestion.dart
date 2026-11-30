// One suggestion sent from "Your suggestions" (a Plus perk), with the team's
// reply when there is one. Plain text both ways: never a link, never
// markdown, and never sent to an AI.

import 'package:flutter/foundation.dart' show immutable;

@immutable
class Suggestion {
  const Suggestion({
    required this.id,
    required this.body,
    required this.createdAt,
    this.reply,
    this.repliedAt,
    this.seen = true,
  });

  /// The server's id for it.
  final String id;

  /// What the person wrote, as the server keeps it.
  final String body;

  /// When it was sent (UTC).
  final DateTime createdAt;

  /// The team's reply, or null while there's none.
  final String? reply;

  /// When the reply was written (UTC), when there's one.
  final DateTime? repliedAt;

  /// Whether the reply has been seen: the server's "seen".
  final bool seen;

  /// The longest suggestion, in characters (code points), as the server
  /// checks it after trimming.
  static const maxBody = 1000;

  /// The longest reply the server lets out.
  static const maxReply = 2000;

  /// The longest id kept.
  static const maxId = 64;

  /// A reply the person hasn't seen yet: Me's dot.
  bool get replyWaiting => reply != null && !seen;

  /// [text] trimmed, when it's one the server takes: not empty and at most
  /// [maxBody] characters. Null otherwise.
  static String? sendable(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || trimmed.runes.length > maxBody) return null;
    return trimmed;
  }

  Suggestion copyWith({bool? seen}) => Suggestion(
    id: id,
    body: body,
    createdAt: createdAt,
    reply: reply,
    repliedAt: repliedAt,
    seen: seen ?? this.seen,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'body': body,
    'created_at': createdAt.toUtc().toIso8601String(),
    if (reply != null) 'reply': reply,
    if (repliedAt != null) 'replied_at': repliedAt!.toUtc().toIso8601String(),
    'seen': seen,
  };

  /// One item, as the server's list or the phone's copy has it; null for
  /// anything else. A reply needs its text; its date may be missing.
  static Suggestion? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], body = json['body'], created = json['created_at'];
    final reply = json['reply'], replied = json['replied_at'], seen = json['seen'];
    if (id is! String || id.isEmpty || id.length > maxId) return null;
    if (body is! String || body.trim().isEmpty || body.runes.length > maxBody) {
      return null;
    }
    final createdAt = created is String ? DateTime.tryParse(created) : null;
    if (createdAt == null) return null;
    if (reply != null &&
        (reply is! String || reply.trim().isEmpty || reply.runes.length > maxReply)) {
      return null;
    }
    if (replied != null && replied is! String) return null;
    final repliedAt = replied is String ? DateTime.tryParse(replied) : null;
    if (replied != null && repliedAt == null) return null;
    if (seen != null && seen is! bool) return null;
    return Suggestion(
      id: id,
      body: body,
      createdAt: createdAt.toUtc(),
      reply: reply as String?,
      repliedAt: reply == null ? null : repliedAt?.toUtc(),
      seen: seen as bool? ?? true,
    );
  }

  /// A list of items ([fromJson] each), newest first; null when [json]
  /// isn't a list or holds one that isn't an item.
  static List<Suggestion>? listFromJson(Object? json, {int max = maxKept}) {
    if (json is! List || json.length > max) return null;
    final items = <Suggestion>[];
    for (final item in json) {
      final s = fromJson(item);
      if (s == null) return null;
      items.add(s);
    }
    return newestFirst(items);
  }

  /// The most items the server lists, and the phone keeps of each copy.
  static const maxKept = 200;

  /// [items] newest first (by when they were sent).
  static List<Suggestion> newestFirst(Iterable<Suggestion> items) =>
      items.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  bool operator ==(Object other) =>
      other is Suggestion &&
      other.id == id &&
      other.body == body &&
      other.createdAt == createdAt &&
      other.reply == reply &&
      other.repliedAt == repliedAt &&
      other.seen == seen;

  @override
  int get hashCode => Object.hash(id, body, createdAt, reply, repliedAt, seen);

  @override
  String toString() => 'Suggestion($id${reply == null ? '' : ', replied'})';
}
