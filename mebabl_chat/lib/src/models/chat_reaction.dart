import 'json_helpers.dart';

class MebablChatReaction {
  final String accountId;
  final String reaction;
  final DateTime? createdAtUtc;

  const MebablChatReaction({
    required this.accountId,
    required this.reaction,
    this.createdAtUtc,
  });

  factory MebablChatReaction.fromJson(Map<String, dynamic> json) {
    return MebablChatReaction(
      accountId: requiredString(json, 'accountId'),
      reaction: requiredString(json, 'reaction'),
      createdAtUtc: optionalDateTime(json['createdAtUtc'] ?? json['createdAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'accountId': accountId,
        'reaction': reaction,
        'createdAtUtc': createdAtUtc?.toIso8601String(),
      };
}
