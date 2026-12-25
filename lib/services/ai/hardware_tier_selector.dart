/// On-device vision model hardware capability profile and tier selection.
enum LocalAiTier {
  /// Under 3 GB RAM or low free storage: OCR only, no local LLM/VLM download.
  ocrOnly,

  /// 3-5.9 GB RAM: ML Kit OCR + deterministic Indian receipt/UPI rules.
  ocrPlusRules,

  /// 6-7.9 GB RAM + >= 3 GB free: small quantized VLM downloaded on demand.
  smallVlm,

  /// >= 8 GB RAM + AICore/NPU or >= 4 GB free: AICore Gemini Nano or larger VLM.
  highVlmOrAiCore,
}

class DeviceAiCapabilities {
  const DeviceAiCapabilities({
    required this.totalRamMb,
    required this.freeStorageMb,
    required this.cpuCores,
    required this.androidApiLevel,
    this.hasAiCore = false,
    this.hasGpuDelegate = false,
    this.batterySaverOn = false,
    this.isOverheating = false,
  });

  final int totalRamMb;
  final int freeStorageMb;
  final int cpuCores;
  final int androidApiLevel;
  final bool hasAiCore;
  final bool hasGpuDelegate;
  final bool batterySaverOn;
  final bool isOverheating;
}

class TierRecommendation {
  const TierRecommendation({
    required this.tier,
    required this.recommendedModel,
    required this.fallbackModel,
    required this.downloadSizeMb,
    required this.reason,
  });

  final LocalAiTier tier;
  final String recommendedModel;
  final String fallbackModel;
  final int downloadSizeMb;
  final String reason;
}

class HardwareTierSelector {
  HardwareTierSelector._();

  static TierRecommendation recommend(DeviceAiCapabilities caps) {
    if (caps.batterySaverOn || caps.isOverheating) {
      return const TierRecommendation(
        tier: LocalAiTier.ocrPlusRules,
        recommendedModel: 'mlkit_ocr_rules',
        fallbackModel: 'manual_review',
        downloadSizeMb: 0,
        reason: 'Battery saver or thermal throttling active; using lightweight OCR + rules.',
      );
    }

    if (caps.totalRamMb < 3072 || caps.freeStorageMb < 512) {
      return const TierRecommendation(
        tier: LocalAiTier.ocrOnly,
        recommendedModel: 'mlkit_ocr_latin',
        fallbackModel: 'manual_review',
        downloadSizeMb: 0,
        reason: 'Limited RAM or free storage; avoiding large model downloads.',
      );
    }

    if (caps.totalRamMb < 6144 || caps.freeStorageMb < 3072) {
      return const TierRecommendation(
        tier: LocalAiTier.ocrPlusRules,
        recommendedModel: 'mlkit_ocr_rules',
        fallbackModel: 'mlkit_ocr_latin',
        downloadSizeMb: 20,
        reason: 'Mid-tier memory; OCR + deterministic rules delivers best speed and reliability.',
      );
    }

    if (caps.totalRamMb >= 8192 &&
        (caps.hasAiCore || caps.freeStorageMb >= 4096)) {
      return TierRecommendation(
        tier: LocalAiTier.highVlmOrAiCore,
        recommendedModel:
            caps.hasAiCore ? 'aicore_gemini_nano' : 'qwen2_vl_2b_q4',
        fallbackModel: 'mlkit_ocr_rules',
        downloadSizeMb: caps.hasAiCore ? 0 : 1850,
        reason: caps.hasAiCore
            ? 'Device supports Android AICore / Gemini Nano.'
            : 'High RAM and free storage available for quantized vision model.',
      );
    }

    return const TierRecommendation(
      tier: LocalAiTier.smallVlm,
      recommendedModel: 'smolvlm_500m_q4',
      fallbackModel: 'mlkit_ocr_rules',
      downloadSizeMb: 480,
      reason: '6+ GB RAM available; small quantized vision model recommended as optional fallback.',
    );
  }
}
