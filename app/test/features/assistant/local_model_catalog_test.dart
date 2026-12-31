import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/features/assistant/domain/local_model_catalog.dart';

void main() {
  group('LocalModelCatalog RAM tiers', () {
    test('smallest model fits at the 5 GB gate, larger ones need 6 GB', () {
      expect(
        LocalModelCatalog.fitsRam(
          LocalModelCatalog.intentModel,
          LocalModelCatalog.minTotalMemoryBytes,
        ),
        isTrue,
      );
      expect(
        LocalModelCatalog.fitsRam(
          LocalModelCatalog.intentModel,
          LocalModelCatalog.minTotalMemoryBytes - 1,
        ),
        isFalse,
      );
      expect(
        LocalModelCatalog.fitsRam(LocalModelCatalog.qwen25_15b, 5500000000),
        isFalse,
      );
      expect(
        LocalModelCatalog.fitsRam(LocalModelCatalog.qwen25_15b, 6000000000),
        isTrue,
      );
      expect(
        LocalModelCatalog.fitsRam(LocalModelCatalog.qwen3_17b, 6000000000),
        isTrue,
      );
      expect(
        LocalModelCatalog.fitsRam(LocalModelCatalog.intentModel, null),
        isFalse,
      );
    });

    test('recommends the strongest model that fits the detected RAM', () {
      expect(LocalModelCatalog.recommendedForRam(null), isNull);
      expect(
        LocalModelCatalog.recommendedForRam(4000000000),
        isNull,
        reason: 'below the 5 GB gate: smart search only',
      );
      expect(
        LocalModelCatalog.recommendedForRam(5200000000),
        LocalModelCatalog.intentModel,
      );
      expect(
        LocalModelCatalog.recommendedForRam(7660000000),
        LocalModelCatalog.qwen3_17b,
        reason: 'a ~7.7 GB phone gets the strongest fitting catalog model',
      );
    });

    test('catalog pins sizes, checksums, licenses, and RAM minimums', () {
      expect(LocalModelCatalog.models, hasLength(3));
      for (final model in LocalModelCatalog.models) {
        expect(model.sha256, hasLength(64), reason: model.id);
        expect(model.sizeBytes, greaterThan(0), reason: model.id);
        expect(model.licenseLabel, 'Apache-2.0', reason: model.id);
        expect(model.url, startsWith('https://huggingface.co/'));
        expect(LocalModelCatalog.byId(model.id), same(model));
      }
      expect(LocalModelCatalog.intentModel.minRamBytes, 5000000000);
      expect(LocalModelCatalog.qwen3_17b.minRamBytes, 6000000000);
      expect(LocalModelCatalog.customModel.isCustom, isTrue);
      expect(LocalModelCatalog.byId('custom'), LocalModelCatalog.customModel);
      expect(LocalModelCatalog.byId('nope'), isNull);
    });
  });
}
