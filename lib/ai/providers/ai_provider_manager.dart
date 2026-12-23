import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_provider_config.dart';
import 'ai_constants.dart';
import '../../services/system/logger_service.dart';

/// AI service provider management service
///
/// Manages multiple service provider configurations and capability bindings
class AIProviderManager {
  static const String _tag = 'AIProviderManager';
  static const String _keyProviders = 'ai_providers_v2';
  static const String _keyBinding = 'ai_capability_binding_v2';

  /// Global callback: Any place that changes providers / binding / custom_prompt calls this.
  /// When sync_providers starts, it injects an implementation to "push AI config to server",
  /// seamlessly synchronizing changes to another device + web. Fire-and-forget, non-throwing.
  static void Function()? onConfigChanged;

  /// Save custom prompt. Follows the same pattern as providers/binding, via unified onConfigChanged.
  static Future<void> saveCustomPrompt(String prompt) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ai_custom_prompt', prompt);
    try {
      onConfigChanged?.call();
    } catch (e, st) {
      logger.warning(_tag, 'Failed to trigger onConfigChanged: $e', st);
    }
  }

  /// Generate a simple unique ID
  static String _generateId() {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final random = Random().nextInt(999999).toString().padLeft(6, '0');
    return 'provider_${timestamp}_$random';
  }

  /// Get all service provider configurations
  static Future<List<AIServiceProviderConfig>> getProviders() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(_keyProviders);

    if (jsonStr == null || jsonStr.isEmpty) {
      // First-time use, attempt migration from old configuration
      await migrateFromOldConfig();

      // Re-read after migration
      final migratedStr = prefs.getString(_keyProviders);
      if (migratedStr == null || migratedStr.isEmpty) {
        // If still empty after migration, initialize default provider
        final defaultProviders = [AIServiceProviderConfig.zhipuDefault];
        await _saveProviders(defaultProviders);
        return defaultProviders;
      }
      // Migration successful, continue parsing
      return _parseProviders(migratedStr);
    }

    return _parseProviders(jsonStr);
  }

  /// Parse service provider configuration JSON
  static Future<List<AIServiceProviderConfig>> _parseProviders(String jsonStr) async {
    try {
      final jsonList = jsonDecode(jsonStr) as List;
      var providers = jsonList
          .map((e) => AIServiceProviderConfig.fromJson(e as Map<String, dynamic>))
          .toList();

      // Ensure Zhipu GLM always exists
      if (!providers.any((p) => p.id == 'zhipu_glm')) {
        providers.insert(0, AIServiceProviderConfig.zhipuDefault);
        await _saveProviders(providers);
      }

      // Fix: If Zhipu GLM API Key is empty, try reading from old configuration
      final zhipuIndex = providers.indexWhere((p) => p.id == 'zhipu_glm');
      if (zhipuIndex >= 0 && !providers[zhipuIndex].isValid) {
        final prefs = await SharedPreferences.getInstance();
        final oldApiKey = prefs.getString('ai_glm_api_key') ?? '';
        if (oldApiKey.isNotEmpty) {
          logger.info(_tag, 'Restoring Zhipu API Key from old configuration');
          providers[zhipuIndex] = providers[zhipuIndex].copyWith(
            apiKey: oldApiKey,
            textModel: prefs.getString('ai_glm_model') ?? providers[zhipuIndex].textModel,
            visionModel: prefs.getString('ai_glm_vision_model') ?? providers[zhipuIndex].visionModel,
            audioModel: prefs.getString('ai_glm_audio_model') ?? providers[zhipuIndex].audioModel,
          );
          await _saveProviders(providers);
        }
      }

      return providers;
    } catch (e, st) {
      logger.error(_tag, 'Failed to parse service provider configuration', e, st);
      return [AIServiceProviderConfig.zhipuDefault];
    }
  }

  /// Get a single service provider configuration
  static Future<AIServiceProviderConfig?> getProvider(String id) async {
    final providers = await getProviders();
    try {
      return providers.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Add a service provider
  static Future<AIServiceProviderConfig> addProvider({
    required String name,
    required String apiKey,
    required String baseUrl,
    String textModel = '',
    String visionModel = '',
    String audioModel = '',
  }) async {
    final providers = await getProviders();

    final newProvider = AIServiceProviderConfig(
      id: _generateId(),
      name: name,
      isBuiltIn: false,
      apiKey: apiKey,
      baseUrl: baseUrl,
      textModel: textModel,
      visionModel: visionModel,
      audioModel: audioModel,
      createdAt: DateTime.now(),
    );

    providers.add(newProvider);
    await _saveProviders(providers);

    logger.info(_tag, 'Add service provider: ${newProvider.name}');
    return newProvider;
  }

  /// Directly add service provider configuration (keeping original ID, used for config import)
  static Future<void> addProviderWithConfig(AIServiceProviderConfig provider) async {
    final providers = await getProviders();
    providers.add(provider);
    await _saveProviders(providers);
    logger.info(_tag, 'Import service provider: ${provider.name} (ID: ${provider.id})');
  }

  /// Update service provider
  static Future<void> updateProvider(AIServiceProviderConfig provider) async {
    final providers = await getProviders();
    final index = providers.indexWhere((p) => p.id == provider.id);

    if (index >= 0) {
      providers[index] = provider;
      await _saveProviders(providers);
      logger.info(_tag, 'Update service provider: ${provider.name}');
    }
  }

  /// Delete service provider
  static Future<bool> deleteProvider(String id) async {
    final providers = await getProviders();
    final provider = providers.firstWhere(
      (p) => p.id == id,
      orElse: () => AIServiceProviderConfig.zhipuDefault,
    );

    // Built-in service providers cannot be deleted
    if (provider.isBuiltIn) {
      logger.warning(_tag, 'Cannot delete built-in service provider');
      return false;
    }

    providers.removeWhere((p) => p.id == id);
    await _saveProviders(providers);

    // If the deleted service provider is currently in use, reset to default
    final binding = await getCapabilityBinding();
    var needUpdate = false;
    var newBinding = binding;

    if (binding.textProviderId == id) {
      newBinding = newBinding.copyWith(textProviderId: 'zhipu_glm');
      needUpdate = true;
    }
    if (binding.visionProviderId == id) {
      newBinding = newBinding.copyWith(visionProviderId: 'zhipu_glm');
      needUpdate = true;
    }
    if (binding.speechProviderId == id) {
      newBinding = newBinding.copyWith(speechProviderId: 'zhipu_glm');
      needUpdate = true;
    }

    if (needUpdate) {
      await saveCapabilityBinding(newBinding);
    }

    logger.info(_tag, 'Delete service provider: ${provider.name}');
    return true;
  }

  /// Save service provider list
  static Future<void> _saveProviders(List<AIServiceProviderConfig> providers) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = jsonEncode(providers.map((p) => p.toJson()).toList());
    await prefs.setString(_keyProviders, jsonStr);
    try {
      onConfigChanged?.call();
    } catch (e, st) {
      logger.warning(_tag, 'Failed to trigger onConfigChanged: $e', st);
    }
  }

  /// Get capability binding configuration
  static Future<AICapabilityBinding> getCapabilityBinding() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(_keyBinding);

    if (jsonStr == null || jsonStr.isEmpty) {
      return AICapabilityBinding.defaultBinding;
    }

    try {
      final json = jsonDecode(jsonStr) as Map<String, dynamic>;
      return AICapabilityBinding.fromJson(json);
    } catch (e, st) {
      logger.error(_tag, 'Failed to parse capability binding', e, st);
      return AICapabilityBinding.defaultBinding;
    }
  }

  /// Save capability binding configuration. Triggers onConfigChanged after saving to push current full AI config to server.
  static Future<void> saveCapabilityBinding(AICapabilityBinding binding) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = jsonEncode(binding.toJson());
    await prefs.setString(_keyBinding, jsonStr);
    logger.info(_tag, 'Save capability binding: text=${binding.textProviderId}, vision=${binding.visionProviderId}, speech=${binding.speechProviderId}');
    try {
      onConfigChanged?.call();
    } catch (e, st) {
      logger.warning(_tag, 'Failed to trigger onConfigChanged: $e', st);
    }
  }

  /// Complete snapshot of current AI config, used to push to server and sync to other devices.
  /// Includes providers / binding / custom_prompt / strategy and several switches.
  static Future<Map<String, dynamic>> snapshotForSync() async {
    final prefs = await SharedPreferences.getInstance();
    final providers = await getProviders();
    final binding = await getCapabilityBinding();
    final snapshot = <String, dynamic>{
      'providers': providers.map((p) => p.toJson()).toList(),
      'binding': binding.toJson(),
      'custom_prompt': prefs.getString('ai_custom_prompt') ?? '',
      'strategy': prefs.getString('ai_strategy') ?? '',
      'bill_extraction_enabled':
          prefs.getBool('ai_bill_extraction_enabled') ?? false,
      'use_vision': prefs.getBool('ai_use_vision') ?? false,
    };
    // Voice settings are only carried if explicitly configured locally. Server-side ai_config is a complete replacement;
    // if an unset end carries empty values back, it would clear the voice settings configured on the server by other devices.
    if (prefs.containsKey(AIConstants.keyVoiceTriggerMode)) {
      snapshot['voice_trigger_mode'] =
          prefs.getString(AIConstants.keyVoiceTriggerMode);
    }
    if (prefs.containsKey(AIConstants.keyVoiceSilenceTimeoutMs)) {
      snapshot['voice_silence_timeout_ms'] =
          prefs.getInt(AIConstants.keyVoiceSilenceTimeoutMs);
    }
    return snapshot;
  }

  /// Write the ai_config dict returned by server /profile/me to local SharedPreferences.
  /// Only modify fields different from the server to avoid saveXxx callbacks triggering onConfigChanged loops again.
  static Future<void> applyFromServer(Map<String, dynamic> config) async {
    final prefs = await SharedPreferences.getInstance();

    // providers (compare serialized string, simple and stable)
    final rawProviders = config['providers'];
    if (rawProviders is List) {
      final jsonStr = jsonEncode(rawProviders);
      if (prefs.getString(_keyProviders) != jsonStr) {
        await prefs.setString(_keyProviders, jsonStr);
      }
    }

    final rawBinding = config['binding'];
    if (rawBinding is Map<String, dynamic>) {
      final jsonStr = jsonEncode(rawBinding);
      if (prefs.getString(_keyBinding) != jsonStr) {
        await prefs.setString(_keyBinding, jsonStr);
      }
    }

    final prompt = config['custom_prompt'] as String?;
    if (prompt != null && prefs.getString('ai_custom_prompt') != prompt) {
      await prefs.setString('ai_custom_prompt', prompt);
    }

    final strategy = config['strategy'] as String?;
    if (strategy != null && strategy.isNotEmpty &&
        prefs.getString('ai_strategy') != strategy) {
      await prefs.setString('ai_strategy', strategy);
    }

    final billEnabled = config['bill_extraction_enabled'] as bool?;
    if (billEnabled != null &&
        prefs.getBool('ai_bill_extraction_enabled') != billEnabled) {
      await prefs.setBool('ai_bill_extraction_enabled', billEnabled);
    }

    final useVision = config['use_vision'] as bool?;
    if (useVision != null && prefs.getBool('ai_use_vision') != useVision) {
      await prefs.setBool('ai_use_vision', useVision);
    }

    // Voice trigger mode / silence threshold (write only when different from local to avoid triggering sync loops)
    final voiceTriggerMode = config['voice_trigger_mode'] as String?;
    if (voiceTriggerMode != null &&
        voiceTriggerMode.isNotEmpty &&
        prefs.getString(AIConstants.keyVoiceTriggerMode) != voiceTriggerMode) {
      await prefs.setString(AIConstants.keyVoiceTriggerMode, voiceTriggerMode);
    }
    final voiceSilenceTimeout =
        (config['voice_silence_timeout_ms'] as num?)?.toInt();
    if (voiceSilenceTimeout != null &&
        prefs.getInt(AIConstants.keyVoiceSilenceTimeoutMs) !=
            voiceSilenceTimeout) {
      await prefs.setInt(
          AIConstants.keyVoiceSilenceTimeoutMs, voiceSilenceTimeout);
    }
    logger.info(_tag, 'AI configuration applied from server to local');
  }

  /// Set the service provider for a single capability
  static Future<void> setCapabilityProvider(
    AICapabilityType type,
    String providerId,
  ) async {
    final binding = await getCapabilityBinding();
    AICapabilityBinding newBinding;

    switch (type) {
      case AICapabilityType.text:
        newBinding = binding.copyWith(textProviderId: providerId);
        break;
      case AICapabilityType.vision:
        newBinding = binding.copyWith(visionProviderId: providerId);
        break;
      case AICapabilityType.speech:
        newBinding = binding.copyWith(speechProviderId: providerId);
        break;
    }

    await saveCapabilityBinding(newBinding);
  }

  /// Get the service provider configuration for a specified capability
  static Future<AIServiceProviderConfig?> getProviderForCapability(
    AICapabilityType type,
  ) async {
    final binding = await getCapabilityBinding();
    String? providerId;

    switch (type) {
      case AICapabilityType.text:
        providerId = binding.textProviderId;
        break;
      case AICapabilityType.vision:
        providerId = binding.visionProviderId;
        break;
      case AICapabilityType.speech:
        providerId = binding.speechProviderId;
        break;
    }

    if (providerId == null) {
      return AIServiceProviderConfig.zhipuDefault;
    }

    return await getProvider(providerId);
  }

  /// Whether the provider corresponding to the specified capability is configured (has apiKey).
  /// v3.2.1 removed OCR, so image/voice bookkeeping relies entirely on AI. UI checks before calling, and prompts user to go to AI settings page if unconfigured, preventing users from misunderstanding internal exceptions thrown by vision()/speechToText().
  static Future<bool> isCapabilityConfigured(AICapabilityType type) async {
    final provider = await getProviderForCapability(type);
    return provider != null && provider.isValid;
  }

  /// Migrate old configuration to new format
  static Future<void> migrateFromOldConfig() async {
    final prefs = await SharedPreferences.getInstance();

    // Check if already migrated
    if (prefs.containsKey(_keyProviders)) {
      return;
    }

    logger.info(_tag, 'Starting migration of old configuration');

    // Read old configuration - use keys defined in AIConstants
    final oldProvider = prefs.getString('ai_service_provider') ?? 'zhipuGLM';
    final isCustom = oldProvider == 'custom';

    // Read Zhipu GLM configuration (using correct key)
    final glmApiKey = prefs.getString('ai_glm_api_key') ?? '';
    final glmTextModel = prefs.getString('ai_glm_model') ?? 'glm-4-flash';
    final glmVisionModel = prefs.getString('ai_glm_vision_model') ?? 'glm-4v-flash';
    final glmAudioModel = prefs.getString('ai_glm_audio_model') ?? 'glm-4-voice';

    logger.info(_tag, 'Migrating Zhipu configuration: apiKey=${glmApiKey.isNotEmpty ? "Configured" : "Unconfigured"}');

    final providers = <AIServiceProviderConfig>[
      // Zhipu GLM (read API Key from old configuration)
      AIServiceProviderConfig.zhipuDefault.copyWith(
        apiKey: glmApiKey,
        textModel: glmTextModel,
        visionModel: glmVisionModel,
        audioModel: glmAudioModel,
      ),
    ];

    // If there is a custom service provider configuration, migrate it as well (using correct key)
    final customApiKey = prefs.getString('ai_custom_api_key') ?? '';
    final customBaseUrl = prefs.getString('ai_custom_base_url') ?? '';
    if (customApiKey.isNotEmpty && customBaseUrl.isNotEmpty) {
      providers.add(AIServiceProviderConfig(
        id: 'custom_migrated',
        name: 'Custom Provider',
        apiKey: customApiKey,
        baseUrl: customBaseUrl,
        textModel: prefs.getString('ai_custom_text_model') ?? '',
        visionModel: prefs.getString('ai_custom_vision_model') ?? '',
        audioModel: prefs.getString('ai_custom_audio_model') ?? '',
        createdAt: DateTime.now(),
      ));
      logger.info(_tag, 'Migrating custom service provider configuration');
    }

    await _saveProviders(providers);

    // Set capability bindings
    final defaultProviderId = isCustom && customApiKey.isNotEmpty
        ? 'custom_migrated'
        : 'zhipu_glm';

    await saveCapabilityBinding(AICapabilityBinding(
      textProviderId: defaultProviderId,
      visionProviderId: defaultProviderId,
      speechProviderId: defaultProviderId,
    ));

    logger.info(_tag, 'Configuration migration completed');
  }
}
