import 'package:beetracker/services/ai/hardware_tier_selector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('selects ocrOnly on low RAM or low storage devices', () {
    final rec = HardwareTierSelector.recommend(
      const DeviceAiCapabilities(
        totalRamMb: 2048,
        freeStorageMb: 4000,
        cpuCores: 4,
        androidApiLevel: 31,
      ),
    );
    expect(rec.tier, LocalAiTier.ocrOnly);
    expect(rec.downloadSizeMb, 0);
  });

  test('selects ocrPlusRules on mid-range RAM or thermal throttling', () {
    final mid = HardwareTierSelector.recommend(
      const DeviceAiCapabilities(
        totalRamMb: 4096,
        freeStorageMb: 4000,
        cpuCores: 8,
        androidApiLevel: 34,
      ),
    );
    expect(mid.tier, LocalAiTier.ocrPlusRules);

    final hot = HardwareTierSelector.recommend(
      const DeviceAiCapabilities(
        totalRamMb: 12288,
        freeStorageMb: 10000,
        cpuCores: 8,
        androidApiLevel: 35,
        isOverheating: true,
      ),
    );
    expect(hot.tier, LocalAiTier.ocrPlusRules);
  });

  test('selects smallVlm on 6 GB RAM and highVlmOrAiCore on 8+ GB RAM', () {
    final small = HardwareTierSelector.recommend(
      const DeviceAiCapabilities(
        totalRamMb: 6144,
        freeStorageMb: 3500,
        cpuCores: 8,
        androidApiLevel: 34,
      ),
    );
    expect(small.tier, LocalAiTier.smallVlm);

    final nano = HardwareTierSelector.recommend(
      const DeviceAiCapabilities(
        totalRamMb: 8192,
        freeStorageMb: 5000,
        cpuCores: 8,
        androidApiLevel: 35,
        hasAiCore: true,
      ),
    );
    expect(nano.tier, LocalAiTier.highVlmOrAiCore);
    expect(nano.recommendedModel, 'aicore_gemini_nano');
  });
}
