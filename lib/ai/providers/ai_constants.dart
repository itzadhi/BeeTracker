/// AI service related constants
class AIConstants {
  AIConstants._();

  // SharedPreferences Keys & YAML Keys (unified usage)
  static const String keyGlmApiKey = 'ai_glm_api_key';
  static const String keyGlmModel = 'ai_glm_model';
  static const String keyGlmVisionModel = 'ai_glm_vision_model';
  static const String keyGlmAudioModel = 'ai_glm_audio_model';
  static const String keyAiStrategy = 'ai_strategy';
  static const String keyAiBillExtractionEnabled = 'ai_bill_extraction_enabled';
  static const String keyAiUseVision = 'ai_use_vision';
  static const String keyAiCustomPrompt = 'ai_custom_prompt';

  /// Millisecond threshold for "how long a pause determines speech completion" in auto-detection mode (multi-device sync, see AIProviderManager)
  static const String keyVoiceSilenceTimeoutMs = 'voice_silence_timeout_ms';

  /// Voice trigger mode: auto (auto-detect pause) / hold_to_talk
  static const String keyVoiceTriggerMode = 'voice_trigger_mode';

  // OpenAI compatible protocol configuration
  static const String keyAiServiceProvider = 'ai_service_provider';
  static const String keyCustomBaseUrl = 'ai_custom_base_url';
  static const String keyCustomDefaultModel = 'ai_custom_default_model';
  static const String keyCustomApiKey = 'ai_custom_api_key';
  static const String keyCustomTextModel = 'ai_custom_text_model';
  static const String keyCustomVisionModel = 'ai_custom_vision_model';
  static const String keyCustomAudioModel = 'ai_custom_audio_model';

  // Default models
  /// Default text model
  static const String defaultGlmModel = 'glm-4-flash';

  /// Default vision model
  static const String defaultGlmVisionModel = 'glm-4v-flash';

  /// Default audio model (GLM does not support speech-to-text API yet)
  static const String defaultGlmAudioModel = 'glm-4-voice';

  /// Default execution strategy
  static const String defaultStrategy = 'cloud_first';

  // GLM optional model list (simplified version, consistent with old version)
  /// Text model list
  static const List<String> glmTextModels = [
    'glm-4-flash',
    'glm-4.6',
  ];

  /// Vision model list
  static const List<String> glmVisionModels = [
    'glm-4v-flash',
    'glm-4.6v',
  ];

  /// Audio model list
  static const List<String> glmAudioModels = [
    'glm-4-voice',
  ];

  /// Get model display name
  static String getModelDisplayName(String modelId, {String? fastLabel, String? accurateLabel}) {
    final fast = fastLabel ?? 'Fast';
    final accurate = accurateLabel ?? 'Accurate';

    switch (modelId) {
      // Text models
      case 'glm-4-flash':
        return 'GLM-4-Flash ($fast)';
      case 'glm-4.6':
        return 'GLM-4.6 ($accurate)';
      // Vision models
      case 'glm-4v-flash':
        return 'GLM-4V-Flash ($fast)';
      case 'glm-4.6v':
        return 'GLM-4.6V ($accurate)';
      // Audio models
      case 'glm-4-voice':
        return 'GLM-4-Voice (Voice)';
      default:
        return modelId;
    }
  }
}
