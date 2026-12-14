class AvatarStep {
  final String token;
  final String animationKey;

  const AvatarStep({required this.token, required this.animationKey});

  factory AvatarStep.fromJson(Map<String, dynamic> json) {
    return AvatarStep(
      token: (json['token'] ?? '').toString(),
      animationKey: (json['animation_key'] ?? '').toString(),
    );
  }
}

class TextToGlossResult {
  final String simplifiedText;
  final List<String> glossTokens;
  final List<AvatarStep> avatarSequence;
  final bool cached;

  const TextToGlossResult({
    required this.simplifiedText,
    required this.glossTokens,
    required this.avatarSequence,
    required this.cached,
  });

  factory TextToGlossResult.fromJson(Map<String, dynamic> json) {
    final data = (json['data'] as Map<String, dynamic>? ?? const {});
    final seqList = (data['avatar_sequence'] as List<dynamic>? ?? const [])
        .map((e) => AvatarStep.fromJson(e as Map<String, dynamic>))
        .toList();
    return TextToGlossResult(
      simplifiedText: (data['simplified_text'] ?? '').toString(),
      glossTokens: List<String>.from(data['gloss_tokens'] ?? const []),
      avatarSequence: seqList,
      cached: data['cached'] == true,
    );
  }
}

class GlossToTextResult {
  final String naturalText;
  final String tone;
  final bool cached;

  const GlossToTextResult({
    required this.naturalText,
    required this.tone,
    required this.cached,
  });

  factory GlossToTextResult.fromJson(Map<String, dynamic> json) {
    final data = (json['data'] as Map<String, dynamic>? ?? const {});
    return GlossToTextResult(
      naturalText: (data['natural_text'] ?? '').toString(),
      tone: (data['tone'] ?? '').toString(),
      cached: data['cached'] == true,
    );
  }
}
