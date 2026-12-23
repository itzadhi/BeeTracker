/// AI service provider configuration
///
/// Stores complete configuration information for a single service provider
class AIServiceProviderConfig {
  /// Unique identifier (UUID)
  final String id;

  /// Display name (e.g., "Zhipu GLM", "SiliconFlow")
  final String name;

  /// Whether it is a built-in provider (Zhipu GLM is built-in and cannot be deleted)
  final bool isBuiltIn;

  /// API Key
  final String apiKey;

  /// Base URL (required for custom providers)
  final String baseUrl;

  /// Text model
  final String textModel;

  /// Vision model
  final String visionModel;

  /// Audio model
  final String audioModel;

  /// Creation time
  final DateTime createdAt;

  const AIServiceProviderConfig({
    required this.id,
    required this.name,
    this.isBuiltIn = false,
    this.apiKey = '',
    this.baseUrl = '',
    this.textModel = '',
    this.visionModel = '',
    this.audioModel = '',
    required this.createdAt,
  });

  /// Zhipu GLM default configuration
  static AIServiceProviderConfig get zhipuDefault => AIServiceProviderConfig(
        id: 'zhipu_glm',
        name: '智谱GLM',
        isBuiltIn: true,
        baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
        textModel: 'glm-4-flash',
        visionModel: 'glm-4v-flash',
        audioModel: 'glm-4-voice',
        createdAt: DateTime(2024, 1, 1),
      );

  /// Whether configuration is valid (at least has API Key)
  bool get isValid => apiKey.isNotEmpty;

  /// Whether text chat is supported
  bool get supportsText => textModel.isNotEmpty;

  /// Whether image understanding is supported
  bool get supportsVision => visionModel.isNotEmpty;

  /// Whether speech-to-text is supported
  bool get supportsSpeech => audioModel.isNotEmpty;

  /// Copy and modify
  AIServiceProviderConfig copyWith({
    String? id,
    String? name,
    bool? isBuiltIn,
    String? apiKey,
    String? baseUrl,
    String? textModel,
    String? visionModel,
    String? audioModel,
    DateTime? createdAt,
  }) {
    return AIServiceProviderConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      apiKey: apiKey ?? this.apiKey,
      baseUrl: baseUrl ?? this.baseUrl,
      textModel: textModel ?? this.textModel,
      visionModel: visionModel ?? this.visionModel,
      audioModel: audioModel ?? this.audioModel,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  /// Create from JSON
  factory AIServiceProviderConfig.fromJson(Map<String, dynamic> json) {
    return AIServiceProviderConfig(
      id: json['id'] as String,
      name: json['name'] as String,
      isBuiltIn: json['isBuiltIn'] as bool? ?? false,
      apiKey: json['apiKey'] as String? ?? '',
      baseUrl: json['baseUrl'] as String? ?? '',
      textModel: json['textModel'] as String? ?? '',
      visionModel: json['visionModel'] as String? ?? '',
      audioModel: json['audioModel'] as String? ?? '',
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : DateTime.now(),
    );
  }

  /// Convert to JSON
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'isBuiltIn': isBuiltIn,
      'apiKey': apiKey,
      'baseUrl': baseUrl,
      'textModel': textModel,
      'visionModel': visionModel,
      'audioModel': audioModel,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  @override
  String toString() => 'AIServiceProviderConfig(id: $id, name: $name)';
}

/// AI capability binding configuration
///
/// Stores which provider each capability uses
class AICapabilityBinding {
  /// Service provider ID used for text chat
  final String? textProviderId;

  /// Service provider ID used for image understanding
  final String? visionProviderId;

  /// Service provider ID used for speech-to-text
  final String? speechProviderId;

  const AICapabilityBinding({
    this.textProviderId,
    this.visionProviderId,
    this.speechProviderId,
  });

  /// Default binding (uses Zhipu GLM for all)
  static const AICapabilityBinding defaultBinding = AICapabilityBinding(
    textProviderId: 'zhipu_glm',
    visionProviderId: 'zhipu_glm',
    speechProviderId: 'zhipu_glm',
  );

  /// 复制并修改
  AICapabilityBinding copyWith({
    String? textProviderId,
    String? visionProviderId,
    String? speechProviderId,
  }) {
    return AICapabilityBinding(
      textProviderId: textProviderId ?? this.textProviderId,
      visionProviderId: visionProviderId ?? this.visionProviderId,
      speechProviderId: speechProviderId ?? this.speechProviderId,
    );
  }

  /// 从 JSON 创建
  factory AICapabilityBinding.fromJson(Map<String, dynamic> json) {
    return AICapabilityBinding(
      textProviderId: json['textProviderId'] as String?,
      visionProviderId: json['visionProviderId'] as String?,
      speechProviderId: json['speechProviderId'] as String?,
    );
  }

  /// Convert to JSON
  Map<String, dynamic> toJson() {
    return {
      'textProviderId': textProviderId,
      'visionProviderId': visionProviderId,
      'speechProviderId': speechProviderId,
    };
  }
}

/// AI capability type
enum AICapabilityType {
  /// Text chat
  text,

  /// Image understanding
  vision,

  /// Speech-to-text
  speech,
}

extension AICapabilityTypeExtension on AICapabilityType {
  String get displayName {
    switch (this) {
      case AICapabilityType.text:
        return '文本对话';
      case AICapabilityType.vision:
        return '图片理解';
      case AICapabilityType.speech:
        return '语音转文字';
    }
  }

  String get icon {
    switch (this) {
      case AICapabilityType.text:
        return '💬';
      case AICapabilityType.vision:
        return '🖼️';
      case AICapabilityType.speech:
        return '🎤';
    }
  }
}
