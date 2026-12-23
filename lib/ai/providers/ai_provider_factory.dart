import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:agentcore/agentcore.dart';
import 'package:dio/dio.dart';
import '../../utils/app_localizations_resolver.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_ai_kit/flutter_ai_kit.dart';
import 'package:flutter_ai_kit_openai/flutter_ai_kit_openai.dart'
    show OpenAIException;
import 'package:flutter_ai_kit_zhipu/flutter_ai_kit_zhipu.dart';

import 'ai_provider_config.dart';
import 'ai_provider_manager.dart';
import '../../services/system/logger_service.dart';

/// AI Provider Factory class
///
/// Unifies management of AI base capabilities, shielding underlying provider differences.
/// Supports multi-provider configuration, where each capability can use a different provider.
class AIProviderFactory {
  AIProviderFactory._();

  static Dio? _dio;

  /// Get/create Dio instance
  static Dio _getDio(AIServiceProviderConfig config) {
    _dio ??= Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 60),
      receiveTimeout: const Duration(seconds: 60),
    ));
    _dio!.options.baseUrl = config.baseUrl;
    _dio!.options.headers = {
      'Authorization': 'Bearer ${config.apiKey}',
      'Content-Type': 'application/json',
    };
    return _dio!;
  }

  // ============================================================
  // Base Capability Interfaces
  // ============================================================

  /// Text Chat
  ///
  /// [prompt] User input
  /// [systemPrompt] System prompt (optional)
  /// [temperature] Temperature (optional, default 0.7)
  /// Returns AI response text
  static Future<String> chat(
    String prompt, {
    String? systemPrompt,
    double temperature = 0.7,
    String? logTag,
  }) async {
    final tag = logTag ?? 'AIFactory';

    // Get the provider corresponding to text capability
    final config = await AIProviderManager.getProviderForCapability(
      AICapabilityType.text,
    );

    if (config == null || !config.isValid) {
      throw AIException(resolveAppLocalizations(null).aiProviderNotConfiguredText);
    }

    if (!config.supportsText) {
      throw AIException(resolveAppLocalizations(null)
          .aiProviderMissingTextModelFor(config.name));
    }

    logger.debug(tag, 'Initiating text chat (${config.name}, model: ${config.textModel})');

    if (config.isBuiltIn) {
      return _chatZhipu(config, prompt, systemPrompt, temperature);
    } else {
      return _chatOpenAI(config, prompt, systemPrompt, temperature);
    }
  }

  /// Real Server-Sent Events from an OpenAI-compatible tool-call endpoint.
  /// Each yielded map is one parsed `data:` payload; callers aggregate content
  /// and fragmented tool-call arguments while presenting updates immediately.
  static Stream<Map<String, dynamic>> chatWithToolsStream({
    required List<Map<String, dynamic>> messages,
    required List<Map<String, dynamic>> tools,
    String? logTag,
  }) async* {
    final config = await AIProviderManager.getProviderForCapability(
      AICapabilityType.text,
    );
    if (config == null || !config.isValid || !config.supportsText) {
      throw AIException(resolveAppLocalizations(null).aiProviderNotConfiguredTextUsable);
    }
    logger.debug(logTag ?? 'AgentNativeTools',
        'Initiating native tool streaming chat (${config.name}, model: ${config.textModel})');
    yield* chatWithToolsStreamForConfig(
      config: config,
      messages: messages,
      tools: tools,
      logTag: logTag,
    );
  }

  @visibleForTesting
  static Stream<Map<String, dynamic>> chatWithToolsStreamForConfig({
    required AIServiceProviderConfig config,
    required List<Map<String, dynamic>> messages,
    required List<Map<String, dynamic>> tools,
    String? logTag,
    Dio? client,
  }) {
    final cancelToken = CancelToken();
    final output = StreamController<Map<String, dynamic>>(sync: true);
    late StreamSubscription<Map<String, dynamic>> subscription;
    output.onListen = () {
      final payload = _toolCompletionPayload(
        config: config, messages: messages, tools: tools, stream: true,
      );
      subscription = _readToolCompletion(
          client ?? _getDio(config), payload, cancelToken, logTag)
          .listen(output.add, onError: output.addError, onDone: output.close);
    };
    output.onPause = () => subscription.pause();
    output.onResume = () => subscription.resume();
    // Dio can keep its underlying HTTP body paused after the parsed SSE
    // stream ends. Abort only this request, including while waiting for data.
    output.onCancel = () {
      cancelToken.cancel();
      return subscription.cancel();
    };
    return output.stream;
  }

  static Stream<Map<String, dynamic>> _readToolCompletion(
    Dio dio,
    Map<String, Object?> payload,
    CancelToken cancelToken,
    String? logTag,
  ) async* {
    try {
      await for (final chunk in _streamToolCompletion(dio, payload, cancelToken)) {
        yield chunk;
      }
    } on DioException catch (error) {
      if (cancelToken.isCancelled) return;
      if (!_mayRejectStreaming(error)) {
        throw _toolRequestException(error);
      }
      logger.info(logTag ?? 'AgentNativeTools', 'Provider rejected streaming tool request, automatically falling back to non-streaming');
      try {
        final response = await _postToolCompletion(
          dio,
          {...payload, 'stream': false},
          cancelToken: cancelToken,
        );
        yield _normalizeCompletion(response);
      } on DioException catch (fallbackError) {
        if (cancelToken.isCancelled) return;
        throw _toolRequestException(fallbackError);
      } on FormatException catch (_) {
        throw AIException(
          'Provider returned an unparsable non-streaming tool call response',
          code: AIExceptionCode.invalidResponse,
        );
      }
    } on FormatException catch (_) {
      throw AIException(
        'Provider returned an unparsable tool call response',
        code: AIExceptionCode.invalidResponse,
      );
    }
  }

  static Map<String, Object?> _toolCompletionPayload({
    required AIServiceProviderConfig config,
    required List<Map<String, dynamic>> messages,
    required List<Map<String, dynamic>> tools,
    required bool stream,
  }) {
    final payload = <String, Object?>{
      'model': config.textModel,
      'messages': messages,
      'temperature': 0.1,
      'stream': stream,
    };
    // Keep an explicit no-tool choice during finalization. DeepSeek-compatible
    // gateways may otherwise emit textual DSML markup after a tool turn.
    if (tools.isNotEmpty) {
      payload['tools'] = tools;
      payload['tool_choice'] = 'auto';
    } else {
      payload['tool_choice'] = 'none';
    }
    return payload;
  }

  static Stream<Map<String, dynamic>> _streamToolCompletion(
    Dio dio,
    Map<String, Object?> payload,
    CancelToken cancelToken, {
    int strippedParameterCount = 0,
  }) async* {
    final Response<ResponseBody> response;
    try {
      response = await dio.post<ResponseBody>(
        '/chat/completions',
        data: payload,
        cancelToken: cancelToken,
        options: Options(responseType: ResponseType.stream),
      );
    } on DioException catch (error) {
      await OpenAIException.decodeStreamErrorResponse(error);
      final rejected = rejectedChatParam(
        Map<String, dynamic>.from(payload),
        error.response?.statusCode,
        error.response?.data?.toString() ?? '',
      );
      // Retry optional parameter incompatibilities in SSE mode first. Never
      // strip the tool catalog or stream flag; genuine stream rejection still
      // follows the existing bounded non-streaming fallback in the caller.
      if ((error.response?.statusCode == 400 ||
              error.response?.statusCode == 422) &&
          rejected != null &&
          rejected != 'tools' &&
          rejected != 'stream' &&
          strippedParameterCount < _maxParamStrips) {
        logger.info('AgentNativeTools', 'Provider does not accept $rejected, keeping streaming and removing parameter to retry');
        yield* _streamToolCompletion(
          dio,
          Map<String, Object?>.of(payload)..remove(rejected),
          cancelToken,
          strippedParameterCount: strippedParameterCount + 1,
        );
        return;
      }
      rethrow;
    }
    final body = response.data;
    if (body == null) {
      throw AIException(
        'Provider did not return tool call response',
        code: AIExceptionCode.invalidResponse,
      );
    }
    final contentType = response.headers.value(Headers.contentTypeHeader) ?? '';
    if (!contentType.toLowerCase().contains('text/event-stream')) {
      final bytes = await body.stream
          .map<List<int>>(List<int>.from)
          .fold<List<int>>(<int>[], (buffer, chunk) => buffer..addAll(chunk));
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) throw const FormatException();
      yield _normalizeCompletion(Map<String, dynamic>.from(decoded));
      return;
    }
    await for (final line in body.stream
        .map<List<int>>(List<int>.from)
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data == '[DONE]') return;
      if (data.isEmpty) continue;
      final decoded = jsonDecode(data);
      if (decoded is Map) {
        final mapped = Map<String, dynamic>.from(decoded);
        _throwEmbeddedToolError(mapped);
        yield mapped;
      }
    }
  }

  static Future<Map<String, dynamic>> _postToolCompletion(
    Dio dio,
    Map<String, Object?> payload, {
    bool retryWithoutToolChoice = true,
    int strippedParameterCount = 0,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await dio.post<dynamic>(
        '/chat/completions',
        data: payload,
        cancelToken: cancelToken,
      );
      final data = response.data;
      if (data is! Map) throw const FormatException();
      final mapped = Map<String, dynamic>.from(data);
      _throwEmbeddedToolError(mapped);
      return mapped;
    } on DioException catch (error) {
      final message = _extractDioError(error);
      final rejected = rejectedChatParam(
        Map<String, dynamic>.from(payload),
        error.response?.statusCode,
        error.response?.data?.toString() ?? message,
      );
      final mayStrip = rejected != null &&
          rejected != 'tools' &&
          (rejected != 'tool_choice' || retryWithoutToolChoice) &&
          strippedParameterCount < _maxParamStrips;
      if (mayStrip) {
        logger.info('AgentNativeTools', 'Provider does not accept $rejected, removing and retrying');
        return _postToolCompletion(
          dio,
          Map<String, Object?>.of(payload)..remove(rejected),
          retryWithoutToolChoice: retryWithoutToolChoice,
          strippedParameterCount: strippedParameterCount + 1,
          cancelToken: cancelToken,
        );
      }
      rethrow;
    }
  }

  static Map<String, dynamic> _normalizeCompletion(
    Map<String, dynamic> completion,
  ) {
    _throwEmbeddedToolError(completion);
    final choices = completion['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) {
      throw const FormatException();
    }
    final choice = Map<String, dynamic>.from(choices.first as Map);
    final message = choice['message'];
    if (message is! Map) throw const FormatException();
    final delta = <String, Object?>{};
    if (message['content'] case final String content when content.isNotEmpty) {
      delta['content'] = content;
    }
    if (message['tool_calls'] case final List calls) {
      delta['tool_calls'] = [
        for (var index = 0; index < calls.length; index++)
          if (calls[index] is Map)
            _normalizeToolCall(calls[index] as Map, index),
      ];
    }
    return {
      'choices': [
        {
          'delta': delta,
          'finish_reason': choice['finish_reason'] ??
              (delta.containsKey('tool_calls') ? 'tool_calls' : 'stop'),
        },
      ],
    };
  }

  static Map<String, dynamic> _normalizeToolCall(Map raw, int index) {
    final call = Map<String, dynamic>.from(raw);
    final rawFunction = call['function'];
    if (rawFunction is Map) {
      final function = Map<String, dynamic>.from(rawFunction);
      final arguments = function['arguments'];
      if (arguments != null && arguments is! String) {
        function['arguments'] = jsonEncode(arguments);
      }
      call['function'] = function;
    }
    return {'index': index, ...call};
  }

  static void _throwEmbeddedToolError(Map<String, dynamic> response) {
    final error = response['error'];
    if (error == null) return;
    final message = error is Map
        ? (error['message'] ?? error['msg'] ?? error).toString()
        : error.toString();
    throw AIException(
      message,
      code: classifyProviderError(null, message, toolRequest: true),
    );
  }

  static bool _mayRejectStreaming(DioException error) {
    final status = error.response?.statusCode;
    if (status == 400 || status == 405 || status == 415 || status == 422) {
      return true;
    }
    return classifyProviderError(status, error.response?.data) ==
        AIExceptionCode.streamingUnsupported;
  }

  static AIException _toolRequestException(DioException error) => AIException(
        _extractDioError(error, logTag: 'AgentNativeTools'),
        code: classifyProviderError(
          error.response?.statusCode,
          error.response?.data,
          toolRequest: true,
        ),
      );

  /// Convert underlying exception to directly displayable text, avoiding leaking Dio/Dart implementation details.
  static String userFacingError(
    Object error, {
    String prefix = 'Verification Failed',
  }) {
    final String detail;
    if (error is AIException) {
      detail = error.message;
    } else if (error is OpenAIException) {
      detail = error.userMessage;
    } else if (error is DioException) {
      detail = OpenAIException.fromDioException(error).userMessage;
    } else {
      detail = 'Provider returned an unrecognized response, please check model name and interface compatibility';
    }
    return '$prefix: $detail';
  }

  /// Classifies only explicit provider signals; a generic occurrence of the
  /// word "tool" is not enough to label a model as incompatible.
  @visibleForTesting
  static AIExceptionCode classifyProviderError(
    int? statusCode,
    Object? responseData, {
    bool toolRequest = false,
  }) {
    final normalized = responseData is String
        ? responseData.toLowerCase()
        : jsonEncode(responseData).toLowerCase();
    if (statusCode == 401 || statusCode == 403) {
      return AIExceptionCode.unauthorized;
    }
    if (statusCode == 429) return AIExceptionCode.rateLimited;
    const nativeToolSignals = <String>[
      'does not support tools',
      'tools are not supported',
      'tool calls are not supported',
      'function calling is not supported',
      'function_call is not supported',
      'unsupported parameter: tools',
      'unsupported field: tools',
      'unknown field: tools',
      'unrecognized request argument supplied: tools',
      'does not support native tools',
      'does not support tool calls',
      'does not support function calling',
    ];
    if (nativeToolSignals.any(normalized.contains)) {
      return AIExceptionCode.nativeToolsUnsupported;
    }
    const streamingSignals = <String>[
      'stream is not supported',
      'streaming is not supported',
      'unsupported parameter: stream',
      'does not support streaming',
    ];
    if (streamingSignals.any(normalized.contains)) {
      return AIExceptionCode.streamingUnsupported;
    }
    if (toolRequest &&
        (statusCode == 404 || statusCode == 405) &&
        (normalized.contains('function calling') ||
            normalized.contains('tool calls'))) {
      return AIExceptionCode.nativeToolsUnsupported;
    }
    return AIExceptionCode.unknown;
  }

  /// Image Understanding
  ///
  /// [image] Image file
  /// [prompt] Prompt
  /// Returns AI's understanding/description of the image
  static Future<String> vision(
    File image,
    String prompt, {
    String? logTag,
  }) async {
    final tag = logTag ?? 'AIFactory';

    // Get the provider corresponding to vision capability
    final config = await AIProviderManager.getProviderForCapability(
      AICapabilityType.vision,
    );

    if (config == null || !config.isValid) {
      throw AIException(resolveAppLocalizations(null).aiProviderNotConfiguredVision);
    }

    if (!config.supportsVision) {
      throw AIException('Provider ${config.name} has no vision model configured');
    }

    logger.debug(tag, 'Initiating image understanding (${config.name}, model: ${config.visionModel})');

    if (config.isBuiltIn) {
      return _visionZhipu(config, image, prompt);
    } else {
      return _visionOpenAI(config, image, prompt);
    }
  }

  /// Speech to Text
  ///
  /// [audio] Audio file
  /// Returns recognized text
  static Future<String> speechToText(
    File audio, {
    String? logTag,
  }) async {
    final tag = logTag ?? 'AIFactory';

    // Get the provider corresponding to speech capability
    final config = await AIProviderManager.getProviderForCapability(
      AICapabilityType.speech,
    );

    if (config == null || !config.isValid) {
      throw AIException(resolveAppLocalizations(null).aiProviderNotConfiguredSpeech);
    }

    if (!config.supportsSpeech) {
      throw AIException('Provider ${config.name} has no speech model configured');
    }

    logger.debug(tag, 'Initiating speech-to-text (${config.name}, model: ${config.audioModel})');

    if (config.isBuiltIn) {
      return _speechToTextZhipu(config, audio);
    } else {
      return _speechToTextOpenAI(config, audio);
    }
  }

  /// Validate whether the current text provider configuration is available
  static Future<(bool success, String? error)> validateConfig({
    String? logTag,
  }) async {
    final config = await AIProviderManager.getProviderForCapability(
      AICapabilityType.text,
    );

    if (config == null) {
      return (false, 'Text chat provider not configured');
    }

    return validateProvider(config, logTag: logTag);
  }

  /// Validate whether the specified provider configuration is available (compatible with old interface)
  static Future<(bool success, String? error)> validateProvider(
    AIServiceProviderConfig config, {
    String? logTag,
  }) async {
    return validateTextCapability(config, logTag: logTag);
  }

  /// Validate text chat capability
  static Future<(bool success, String? error)> validateTextCapability(
    AIServiceProviderConfig config, {
    String? logTag,
    void Function(AgentModelCapabilities capabilities)? onCapabilities,
    @visibleForTesting Dio? client,
  }) async {
    final tag = logTag ?? 'AIFactory';
    logger.info(tag, 'Validating text capability: ${config.name}');
    logger.debug(tag, '  Base URL: ${config.baseUrl}');
    logger.debug(tag, '  Model: ${config.textModel}');

    if (!config.isValid) {
      return (false, resolveAppLocalizations(null).aiProviderNoApiKey);
    }

    if (!config.supportsText) {
      return (false, 'Text model not configured');
    }

    try {
      String response;
      if (config.isBuiltIn) {
        response = await _chatZhipu(config, 'hi', null, 0.7);
      } else {
        response = await _chatOpenAI(
          config,
          'hi',
          null,
          0.7,
          client: client,
        );
      }

      if (response.isNotEmpty) {
        final capabilities = await probeAgentCapabilities(
          config,
          probeStreaming: true,
          logTag: tag,
          client: client,
        );
        onCapabilities?.call(capabilities);
        if (!capabilities.canRunNativeToolAgent) {
          return (
            false,
            capabilities.detail ??
                'Plain text chat is available, but this model did not return native tool calls and cannot be used for the ledger Agent. Please switch to a model supporting function calling/tool calls.',
          );
        }
        logger.info(tag, 'Text and Agent tool capability validation successful: ${config.name}');
        return (true, capabilities.detail);
      } else {
        return (false, resolveAppLocalizations(null).aiProviderEmptyResponse);
      }
    } on AIException catch (e) {
      logger.warning(tag, 'Text capability validation failed: ${e.message}');
      return (false, e.message);
    } catch (e, st) {
      logger.error(tag, 'Text capability validation exception', e, st);
      return (false, userFacingError(e));
    }
  }

  /// Probes native function calling with synthetic data only.
  ///
  /// Forced tool choice is attempted first, then `auto`. A model is considered
  /// Agent-capable only when it returns a structured `tool_calls` entry; plain
  /// text claiming that it called a tool does not pass the probe.
  static Future<AgentModelCapabilities> probeAgentCapabilities(
    AIServiceProviderConfig config, {
    bool probeStreaming = false,
    String? logTag,
    @visibleForTesting Dio? client,
  }) async {
    if (!config.isValid || !config.supportsText) {
      return AgentModelCapabilities(
        text: config.supportsText
            ? AgentCapabilitySupport.unknown
            : AgentCapabilitySupport.unsupported,
        nativeToolCalls: AgentCapabilitySupport.unsupported,
        detail: config.isValid ? 'Text model not configured' : 'API Key not configured',
      );
    }
    final dio = client ?? _getDio(config);
    const probeName = 'beecount_agent_capability_probe';
    const tools = <Map<String, Object?>>[
      {
        'type': 'function',
        'function': {
          'name': probeName,
          'description': 'Used to check whether the model supports structured native tool calls, does not access any user data.',
          'parameters': {
            'type': 'object',
            'properties': {
              'value': {
                'type': 'string',
                'enum': ['ok']
              },
            },
            'required': ['value'],
            'additionalProperties': false,
          },
        },
      },
    ];
    const messages = <Map<String, Object?>>[
      {
        'role': 'user',
        'content':
            'Please call beecount_agent_capability_probe, parameter value must be ok. Do not output plain text.',
      },
    ];
    final base = <String, Object?>{
      'model': config.textModel,
      'messages': messages,
      'tools': tools,
      'temperature': 0,
      'stream': false,
    };
    var forced = AgentCapabilitySupport.unknown;
    Map<String, dynamic>? response;
    Object? forcedError;
    try {
      response = await _postToolCompletion(
        dio,
        {
          ...base,
          'tool_choice': {
            'type': 'function',
            'function': {'name': probeName},
          },
        },
        retryWithoutToolChoice: false,
      );
      forced = _hasToolCall(response, probeName)
          ? AgentCapabilitySupport.supported
          : AgentCapabilitySupport.unknown;
    } on Object catch (error) {
      forcedError = error;
      forced = AgentCapabilitySupport.unsupported;
    }

    if (response == null || !_hasToolCall(response, probeName)) {
      try {
        response = await _postToolCompletion(
          dio,
          {...base, 'tool_choice': 'auto'},
        );
      } on DioException catch (error) {
        final exception = _toolRequestException(error);
        final support = exception.code == AIExceptionCode.nativeToolsUnsupported
            ? AgentCapabilitySupport.unsupported
            : AgentCapabilitySupport.unknown;
        logger.warning(logTag ?? 'AgentCapability', 'Native tool capability probe failed', {
          'provider': config.name,
          'model': config.textModel,
          'error': exception.message,
        });
        return AgentModelCapabilities(
          text: AgentCapabilitySupport.supported,
          nativeToolCalls: support,
          forcedToolChoice: forced,
          detail: support == AgentCapabilitySupport.unsupported
              ? 'Plain text chat is available, but the model or interface does not support native tool calls (tool calls/function calling).'
              : 'Plain text chat is available, but native tool capability cannot be confirmed temporarily: ${exception.message}',
        );
      } on Object catch (error) {
        return AgentModelCapabilities(
          text: AgentCapabilitySupport.supported,
          nativeToolCalls: AgentCapabilitySupport.unknown,
          forcedToolChoice: forced,
          detail: 'Plain text chat is available, but ${userFacingError(error, prefix: 'Tool capability probe failed')}',
        );
      }
    }

    if (!_hasToolCall(response, probeName)) {
      return AgentModelCapabilities(
        text: AgentCapabilitySupport.supported,
        nativeToolCalls: AgentCapabilitySupport.unsupported,
        forcedToolChoice: forced,
        detail: 'Plain text chat is available, but the model did not return structured tool_calls, unable to reliably read or operate the ledger.',
        metadata: {
          if (forcedError != null) 'forcedToolChoiceError': '$forcedError',
        },
      );
    }

    var streaming = AgentCapabilitySupport.unknown;
    if (probeStreaming) {
      final streamingPayload = <String, Object?>{
        ...base,
        'stream': true,
        'tool_choice': 'auto',
      }..remove('temperature');
      streaming = await _probeToolStreaming(dio, streamingPayload);
    }
    final detail = streaming == AgentCapabilitySupport.unsupported
        ? 'Native tool calls available; provider does not support SSE tool streams, runtime will automatically use non-streaming compatibility mode.'
        : 'Native tool calls available.';
    return AgentModelCapabilities(
      text: AgentCapabilitySupport.supported,
      nativeToolCalls: AgentCapabilitySupport.supported,
      streaming: streaming,
      forcedToolChoice: forced,
      detail: detail,
    );
  }

  static bool _hasToolCall(Map<String, dynamic>? response, String name) {
    final choices = response?['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) {
      return false;
    }
    final message = (choices.first as Map)['message'];
    if (message is! Map || message['tool_calls'] is! List) return false;
    for (final call in (message['tool_calls'] as List).whereType<Map>()) {
      final function = call['function'];
      if (function is Map && function['name'] == name) return true;
    }
    return false;
  }

  static Future<AgentCapabilitySupport> _probeToolStreaming(
    Dio dio,
    Map<String, Object?> payload,
  ) async {
    try {
      final response = await dio.post<ResponseBody>(
        '/chat/completions',
        data: payload,
        options: Options(responseType: ResponseType.stream),
      );
      final body = response.data;
      if (body == null) return AgentCapabilitySupport.unknown;
      final contentType =
          response.headers.value(Headers.contentTypeHeader)?.toLowerCase() ??
              '';
      // Drain the small synthetic response so the connection can be reused.
      await body.stream.drain<void>();
      return contentType.contains('text/event-stream')
          ? AgentCapabilitySupport.supported
          : AgentCapabilitySupport.unsupported;
    } on DioException catch (error) {
      await OpenAIException.decodeStreamErrorResponse(error);
      return _mayRejectStreaming(error)
          ? AgentCapabilitySupport.unsupported
          : AgentCapabilitySupport.unknown;
    }
  }

  /// Validate image understanding capability
  static Future<(bool success, String? error)> validateVisionCapability(
    AIServiceProviderConfig config, {
    String? logTag,
  }) async {
    final tag = logTag ?? 'AIFactory';
    logger.info(tag, 'Validating vision capability: ${config.name}');
    logger.debug(tag, '  Base URL: ${config.baseUrl}');
    logger.debug(tag, '  Model: ${config.visionModel}');

    if (!config.isValid) {
      return (false, resolveAppLocalizations(null).aiProviderNoApiKey);
    }

    if (!config.supportsVision) {
      return (false, resolveAppLocalizations(null).aiProviderNoVisionModel);
    }

    try {
      // Create a minimal test image
      final testImageBytes = _createTestImage();
      final tempDir = Directory.systemTemp;
      final testImage = File('${tempDir.path}/bee_test_image.jpg');
      await testImage.writeAsBytes(testImageBytes);

      try {
        String response;
        if (config.isBuiltIn) {
          response = await _visionZhipu(config, testImage, 'Describe this image');
        } else {
          response = await _visionOpenAI(config, testImage, 'Describe this image');
        }

        if (response.isNotEmpty) {
          logger.info(tag, 'Vision capability validation successful: ${config.name}');
          return (true, null);
        } else {
          return (false, resolveAppLocalizations(null).aiProviderEmptyResponse);
        }
      } finally {
        // Clean up test image
        if (await testImage.exists()) {
          await testImage.delete();
        }
      }
    } on AIException catch (e) {
      logger.warning(tag, 'Vision capability validation failed: ${e.message}');
      return (false, e.message);
    } catch (e, st) {
      logger.error(tag, 'Vision capability validation exception', e, st);
      return (false, userFacingError(e));
    }
  }

  /// Validate speech-to-text capability
  static Future<(bool success, String? error)> validateSpeechCapability(
    AIServiceProviderConfig config, {
    String? logTag,
  }) async {
    final tag = logTag ?? 'AIFactory';
    logger.info(tag, 'Validating speech capability: ${config.name}');
    logger.debug(tag, '  Base URL: ${config.baseUrl}');
    logger.debug(tag, '  Model: ${config.audioModel}');

    if (!config.isValid) {
      return (false, resolveAppLocalizations(null).aiProviderNoApiKey);
    }

    if (!config.supportsSpeech) {
      return (false, resolveAppLocalizations(null).aiProviderNoSpeechModel);
    }

    try {
      // Create a minimal test audio (silent WAV)
      final testAudioBytes = _createMinimalWav();
      final tempDir = Directory.systemTemp;
      final testAudio = File('${tempDir.path}/bee_test_audio.wav');
      await testAudio.writeAsBytes(testAudioBytes);

      try {
        if (config.isBuiltIn) {
          await _speechToTextZhipu(config, testAudio);
        } else {
          await _speechToTextOpenAI(config, testAudio);
        }

        // Silent audio returning empty string is also considered success
        logger.info(tag, 'Speech capability validation successful: ${config.name}');
        return (true, null);
      } finally {
        // Clean up test audio
        if (await testAudio.exists()) {
          await testAudio.delete();
        }
      }
    } on AIException catch (e) {
      logger.warning(tag, 'Speech capability validation failed: ${e.message}');
      return (false, e.message);
    } catch (e, st) {
      logger.error(tag, 'Speech capability validation exception', e, st);
      return (false, userFacingError(e));
    }
  }

  /// Create test JPEG image (64x64 pixel red square)
  /// This is a valid JPEG file, can be used directly after base64 decoding
  /// GLM VL model requires image dimensions to be at least 28x28 pixels
  static List<int> _createTestImage() {
    // 64x64 pixel red JPEG image base64 encoded
    const base64Jpeg =
        '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAUDBAQEAwUEBAQFBQUGBwwIBwcHBw8LCwkM'
        'EQ8SEhEPERETFhwXExQaFRERGCEYGh0dHx8fExciJCIeJBweHx7/2wBDAQUFBQcGBw4I'
        'CA4eFBEUHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4e'
        'Hh4eHh7/wAARCABAAEADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQF'
        'BgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEI'
        'I0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNk'
        'ZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLD'
        'xMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEB'
        'AQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJB'
        'UQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZH'
        'SElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaan'
        'qKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oA'
        'DAMBAAIRAxEAPwDyyiiivzo/ssKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiig'
        'AooooAKKKKACiiigAooooAKKKKACiiigAooooA//2Q==';
    return base64Decode(base64Jpeg);
  }

  /// Create minimal WAV audio (1 second silence)
  static List<int> _createMinimalWav() {
    // Simple 16-bit PCM WAV: 44 bytes header + 8000 bytes silence data (1 second 8kHz)
    final sampleRate = 8000;
    final numSamples = sampleRate; // 1 second
    final dataSize = numSamples * 2; // 16-bit = 2 bytes per sample
    final fileSize = 36 + dataSize;

    final buffer = <int>[];

    // RIFF header
    buffer.addAll([0x52, 0x49, 0x46, 0x46]); // "RIFF"
    buffer.addAll(_intToBytes(fileSize, 4)); // file size - 8
    buffer.addAll([0x57, 0x41, 0x56, 0x45]); // "WAVE"

    // fmt chunk
    buffer.addAll([0x66, 0x6D, 0x74, 0x20]); // "fmt "
    buffer.addAll(_intToBytes(16, 4)); // chunk size
    buffer.addAll(_intToBytes(1, 2)); // audio format (PCM)
    buffer.addAll(_intToBytes(1, 2)); // num channels
    buffer.addAll(_intToBytes(sampleRate, 4)); // sample rate
    buffer.addAll(_intToBytes(sampleRate * 2, 4)); // byte rate
    buffer.addAll(_intToBytes(2, 2)); // block align
    buffer.addAll(_intToBytes(16, 2)); // bits per sample

    // data chunk
    buffer.addAll([0x64, 0x61, 0x74, 0x61]); // "data"
    buffer.addAll(_intToBytes(dataSize, 4)); // data size

    // Silence data (all 0)
    for (var i = 0; i < numSamples; i++) {
      buffer.addAll([0x00, 0x00]); // 16-bit silence
    }

    return buffer;
  }

  /// Integer to byte array (little endian)
  static List<int> _intToBytes(int value, int length) {
    final result = <int>[];
    for (var i = 0; i < length; i++) {
      result.add((value >> (i * 8)) & 0xFF);
    }
    return result;
  }

  // ============================================================
  // Zhipu GLM Implementation
  // ============================================================

  static Future<String> _chatZhipu(
    AIServiceProviderConfig config,
    String prompt,
    String? systemPrompt,
    double temperature,
  ) async {
    final provider = ZhipuGLMProvider(
      apiKey: config.apiKey,
      model: config.textModel,
      temperature: temperature,
    );

    final task = _SimpleTask(prompt);
    final result = await provider.execute(task);

    if (!result.success) {
      throw AIException(result.error ?? 'Zhipu GLM call failed');
    }

    return result.data!;
  }

  static Future<String> _visionZhipu(
    AIServiceProviderConfig config,
    File image,
    String prompt,
  ) async {
    final provider = ZhipuGLMProvider(
      apiKey: config.apiKey,
      model: config.visionModel,
      imageFile: image,
      temperature: 0.3,
      // Vision models process large images slower, give 120s to avoid false timeout
      receiveTimeout: const Duration(seconds: 120),
      sendTimeout: const Duration(seconds: 120),
    );

    final task = _SimpleTask(prompt);
    final result = await provider.execute(task);

    if (!result.success) {
      throw AIException(result.error ?? 'Zhipu GLM vision call failed');
    }

    return result.data!;
  }

  static Future<String> _speechToTextZhipu(
    AIServiceProviderConfig config,
    File audio,
  ) async {
    final provider = ZhipuGLMProvider(
      apiKey: config.apiKey,
      model: config.audioModel,
      audioFile: audio,
      // Speech requires uploading audio files, give longer send and receive timeouts
      receiveTimeout: const Duration(seconds: 120),
      sendTimeout: const Duration(seconds: 120),
    );

    final task = _SimpleTask('Please convert the speech content to text, return only the recognized text content without adding any explanations or punctuation.');
    final result = await provider.execute(task);

    if (!result.success) {
      throw AIException(result.error ?? 'Zhipu GLM speech recognition failed');
    }

    return result.data!.trim();
  }

  // ============================================================
  // OpenAI Compatible Implementation
  // ============================================================

  // Keys that must be structurally preserved; other keys (temperature, etc.) can be stripped and resent if rejected by upstream.
  static const _requiredChatKeys = {'model', 'messages', 'stream'};
  static const _maxParamStrips = 3;

  /// When upstream reports 4xx due to "illegal parameter", return the specific optional key it named (candidates come only from keys we sent).
  ///
  /// Reasoning models (Moonshot kimi-k2.5 / OpenAI o1·o3 / DeepSeek-R1) lock temperature to 1,
  /// sending other values returns 400 "invalid temperature: only 1 is allowed for this model", hitting this path.
  /// Does not hardcode parameter/model names, but checks the error text for which key we sent was named.
  @visibleForTesting
  static String? rejectedChatParam(
    Map<String, dynamic> payload,
    int? statusCode,
    String errorBody,
  ) {
    if (statusCode == null || statusCode < 400) return null;
    final low = errorBody.toLowerCase();
    for (final key in payload.keys) {
      if (!_requiredChatKeys.contains(key) && low.contains(key.toLowerCase())) {
        return key;
      }
    }
    return null;
  }

  /// POST /chat/completions; if rejected by an optional parameter, strip and resend, up to [_maxParamStrips] times.
  ///
  /// Normal models: all parameters valid -> success on first try, behavior unchanged (only 4xx enters the parameter-stripping logic).
  /// Reasoning models: temperature etc. locked -> strip -> use model default, passes.
  static Future<Response<dynamic>> _postChatCompletions(
    Dio dio,
    Map<String, dynamic> body,
  ) async {
    var payload = Map<String, dynamic>.of(body);
    for (var attempt = 0;; attempt++) {
      try {
        return await dio.post('/chat/completions', data: payload);
      } on DioException catch (e) {
        final param = rejectedChatParam(
          payload,
          e.response?.statusCode,
          e.response?.data?.toString() ?? '',
        );
        if (param == null || attempt >= _maxParamStrips) rethrow;
        logger.warning('AIFactory', 'Upstream rejected parameter $param, removing and resending');
        payload = Map<String, dynamic>.of(payload)..remove(param);
      }
    }
  }

  static Future<String> _chatOpenAI(
    AIServiceProviderConfig config,
    String prompt,
    String? systemPrompt,
    double temperature, {
    Dio? client,
  }) async {
    final dio = client ?? _getDio(config);

    final messages = <Map<String, dynamic>>[];
    if (systemPrompt != null && systemPrompt.isNotEmpty) {
      messages.add({'role': 'system', 'content': systemPrompt});
    }
    messages.add({'role': 'user', 'content': prompt});

    logger.debug('AIFactory', 'Request: ${config.baseUrl}/chat/completions');

    try {
      final response = await _postChatCompletions(dio, {
        'model': config.textModel,
        'messages': messages,
        'temperature': temperature,
      });

      return _extractChatContent(response, capability: 'text');
    } on DioException catch (e) {
      throw AIException(_extractDioError(e));
    }
  }

  static Future<String> _visionOpenAI(
    AIServiceProviderConfig config,
    File image,
    String prompt,
  ) async {
    final dio = _getDio(config);

    final imageBytes = await image.readAsBytes();
    final base64Image = base64Encode(imageBytes);

    logger.debug('AIFactory', 'Request: ${config.baseUrl}/chat/completions');

    try {
      final response = await dio.post(
        '/chat/completions',
        data: {
          'model': config.visionModel,
          'messages': [
            {
              'role': 'user',
              'content': [
                {'type': 'text', 'text': prompt},
                {
                  'type': 'image_url',
                  'image_url': {
                    'url': 'data:image/jpeg;base64,$base64Image',
                  },
                },
              ],
            },
          ],
        },
      );

      return _extractChatContent(response, capability: 'vision');
    } on DioException catch (e) {
      throw AIException(_extractDioError(e));
    }
  }

  static Future<String> _speechToTextOpenAI(
    AIServiceProviderConfig config,
    File audio,
  ) async {
    final dio = _getDio(config);

    logger.debug('AIFactory', 'Request: ${config.baseUrl}/audio/transcriptions');

    // Only send required parameters for compatibility with providers like SiliconFlow
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(
        audio.path,
        filename: audio.path.split('/').last,
      ),
      'model': config.audioModel,
    });

    try {
      final response = await dio.post(
        '/audio/transcriptions',
        data: formData,
        options: Options(
          headers: {'Content-Type': 'multipart/form-data'},
        ),
      );

      final data = _responseData(response, capability: 'speech');
      final text = data['text'];
      if (text is! String) {
        throw AIException('Provider returned an unrecognized speech response (missing text)');
      }
      return text.trim();
    } on DioException catch (e) {
      throw AIException(_extractDioError(e));
    }
  }

  static Map<String, dynamic> _responseData(
    Response<dynamic> response, {
    required String capability,
  }) {
    final rawData = response.data;
    if (rawData is! Map) {
      throw AIException('Provider returned an unrecognized $capability response (not a JSON object)');
    }
    final data = Map<String, dynamic>.from(rawData);
    if (data['error'] != null) {
      throw AIException(
        OpenAIException.fromResponse(response.statusCode, data).userMessage,
      );
    }
    return data;
  }

  static String _extractChatContent(
    Response<dynamic> response, {
    required String capability,
  }) {
    final data = _responseData(response, capability: capability);
    final choices = data['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) {
      throw AIException('Provider returned an unrecognized $capability response (missing choices)');
    }
    final message = (choices.first as Map)['message'];
    if (message is! Map || message['content'] is! String) {
      throw AIException('Provider returned an unrecognized $capability response (missing message content)');
    }
    return message['content'] as String;
  }

  /// Extract Dio error information
  static String _extractDioError(DioException e, {String? logTag}) {
    final tag = logTag ?? 'AIFactory';
    final statusCode = e.response?.statusCode;
    final responseData = e.response?.data;

    // Print detailed error information for debugging
    logger.warning(tag, 'HTTP Error: $statusCode, Response: $responseData');
    logger.warning(tag, '  Error type: ${e.type}');
    logger.warning(tag, '  Request URL: ${e.requestOptions.uri}');
    if (e.error != null) {
      logger.warning(tag, '  Underlying error: ${e.error}');
    }

    return OpenAIException.fromDioException(e).userMessage;
  }
}

enum AIExceptionCode {
  unknown,
  nativeToolsUnsupported,
  streamingUnsupported,
  invalidResponse,
  unauthorized,
  rateLimited,
}

/// AI Exception
class AIException implements Exception {
  final String message;
  final AIExceptionCode code;

  AIException(this.message, {this.code = AIExceptionCode.unknown});

  @override
  String toString() => message;
}

/// Simple Task
class _SimpleTask extends AITask<String, String> {
  final String prompt;

  _SimpleTask(this.prompt);

  @override
  String get taskType => 'chat';

  @override
  String get input => prompt;

  @override
  Map<String, dynamic> toJson() => {
        'task_type': taskType,
        'prompt': prompt,
      };
}
