import 'dart:io';

import '../providers/ai_provider_factory.dart';
import '../../services/system/logger_service.dart';
import 'ai_extraction_context.dart';
import 'bill_info.dart';
import 'json_response_parser.dart';
import 'prompt_builder.dart';

/// AI multimodal bookkeeping foundation · Extraction engine.
///
/// Converts text / image / audio input + [AiExtractionContext] into
/// `List<BillInfo>`. This layer is the external contract of Layer 1 foundation, independent of Repository /
/// Riverpod / UI, and can be independently unit tested.
abstract class AiExtractionEngine {
  /// Extract bill information from text. Empty list indicates failure or no valid bills.
  ///
  /// [billGuard] Pre-filtering segment, passed as [PromptBuilder.billGuardForImage] for screenshot/auto paths,
  /// and empty string for active inputs like chat.
  Future<List<BillInfo>> extractFromText(
    String text,
    AiExtractionContext context, {
    String billGuard = '',
  });

  /// Extract bill information from image. Empty list indicates failure or no valid bills.
  ///
  /// [billGuard] Pre-filtering segment, passed as [PromptBuilder.billGuardForImage] for screenshot/auto paths,
  /// and empty string for active inputs like manual image selection.
  Future<List<BillInfo>> extractFromImage(
    File image,
    AiExtractionContext context, {
    String billGuard = '',
  });

  /// Extract bill information from audio (speech-to-text → text extraction).
  Future<AudioExtractionResult> extractFromAudio(
    File audio,
    AiExtractionContext context,
  );

  /// Speech-to-text only, do not extract bills.
  Future<String?> speechToText(File audio);
}

/// Audio extraction result (also returns the recognized raw text for easy UI display)
class AudioExtractionResult {
  final List<BillInfo> bills;
  final String? recognizedText;

  const AudioExtractionResult({
    this.bills = const [],
    this.recognizedText,
  });
}

/// Default implementation: `PromptBuilder` + `AIProviderFactory` + `JsonResponseParser`.
class DefaultAiExtractionEngine implements AiExtractionEngine {
  static const String _tag = 'AiExtraction';

  final PromptBuilder _promptBuilder;
  final JsonResponseParser _parser;

  const DefaultAiExtractionEngine({
    PromptBuilder promptBuilder = const PromptBuilder(),
    JsonResponseParser parser = const JsonResponseParser(),
  })  : _promptBuilder = promptBuilder,
        _parser = parser;

  @override
  Future<List<BillInfo>> extractFromText(
    String text,
    AiExtractionContext context, {
    String billGuard = '',
  }) async {
    if (text.trim().isEmpty) {
      logger.warning(_tag, 'Input text is empty');
      return const [];
    }
    try {
      final prompt = _promptBuilder.build(
        context: context,
        inputSource: 'From the following payment bill text',
        billGuard: billGuard,
        ocrText: text,
      );
      logger.debug(_tag, 'Text prompt length: ${prompt.length}');
      logger.debug(_tag, 'Full prompt:\n$prompt');

      final response = await AIProviderFactory.chat(
        prompt,
        temperature: 0.3,
        logTag: _tag,
      );
      return _parser.parse(response);
    } on AIException catch (e) {
      logger.warning(_tag, 'Text bill extraction failed: ${e.message}');
      return const [];
    } catch (e, st) {
      logger.error(_tag, 'Text bill extraction exception', e, st);
      return const [];
    }
  }

  @override
  Future<List<BillInfo>> extractFromImage(
    File image,
    AiExtractionContext context, {
    String billGuard = '',
  }) async {
    if (!await image.exists()) {
      logger.warning(_tag, 'Image file does not exist');
      return const [];
    }
    try {
      final prompt = _promptBuilder.build(
        context: context,
        inputSource: 'Analyze payment bill screenshot, from it',
        billGuard: billGuard,
      );
      logger.debug(_tag, 'Image prompt length: ${prompt.length}');
      logger.debug(_tag, 'Full prompt:\n$prompt');

      final response = await AIProviderFactory.vision(
        image,
        prompt,
        logTag: _tag,
      );
      return _parser.parse(response);
    } on AIException catch (e) {
      logger.warning(_tag, 'Image bill extraction failed: ${e.message}');
      rethrow;
    } catch (e, st) {
      logger.error(_tag, 'Image bill extraction exception', e, st);
      rethrow;
    }
  }

  @override
  Future<AudioExtractionResult> extractFromAudio(
    File audio,
    AiExtractionContext context,
  ) async {
    if (!await audio.exists()) {
      logger.warning(_tag, 'Audio file does not exist');
      return const AudioExtractionResult();
    }
    try {
      logger.info(_tag, 'Step 1: Speech to text');
      final recognizedText = await AIProviderFactory.speechToText(
        audio,
        logTag: _tag,
      );
      logger.info(_tag, 'Recognition result: $recognizedText');
      if (recognizedText.trim().isEmpty) {
        logger.warning(_tag, 'Speech recognition result is empty');
        return const AudioExtractionResult();
      }

      logger.info(_tag, 'Step 2: Extract bill information');
      final bills = await extractFromText(recognizedText, context);
      return AudioExtractionResult(
        bills: bills,
        recognizedText: recognizedText,
      );
    } on AIException catch (e) {
      logger.warning(_tag, 'Audio bill extraction failed: ${e.message}');
      return const AudioExtractionResult();
    } catch (e, st) {
      logger.error(_tag, 'Audio bill extraction exception', e, st);
      return const AudioExtractionResult();
    }
  }

  @override
  Future<String?> speechToText(File audio) async {
    if (!await audio.exists()) {
      logger.warning(_tag, 'Audio file does not exist');
      return null;
    }
    try {
      final text = await AIProviderFactory.speechToText(audio, logTag: _tag);
      return text.trim().isEmpty ? null : text;
    } on AIException catch (e) {
      logger.warning(_tag, 'Speech to text failed: ${e.message}');
      return null;
    } catch (e, st) {
      logger.error(_tag, 'Speech to text exception', e, st);
      return null;
    }
  }
}
