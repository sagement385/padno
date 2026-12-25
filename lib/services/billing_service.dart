import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import '../models/note_models.dart';

class UnitEconomicsEstimate {
  const UnitEconomicsEstimate({
    required this.grossPriceKrw,
    required this.netAfterVatKrw,
    required this.storeFeeKrw,
    required this.developerNetKrw,
    required this.estimatedAiCostKrw,
    required this.contributionMarginKrw,
    required this.marginPercent,
  });

  final int grossPriceKrw;
  final int netAfterVatKrw;
  final int storeFeeKrw;
  final int developerNetKrw;
  final int estimatedAiCostKrw;
  final int contributionMarginKrw;
  final double marginPercent;
}

/// Unified Apple StoreKit 2 / Google Play Billing Service (Guideline 3.1.1 / 3.1.2).
/// Supports native store purchase & restore on iPad/Galaxy Tab, plus transparent sandbox preview
/// on desktop/web/emulator builds without active Play Store/App Store accounts.
class SkyNoteBillingService {
  static const String monthlyProductId = 'skynote_pro_monthly_5000';
  static const String yearlyProductId = 'skynote_pro_yearly_50000';

  bool _storeAvailable = false;
  List<ProductDetails> _storeProducts = const [];
  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;

  bool get isNativeStoreAvailable => _storeAvailable;
  List<ProductDetails> get storeProducts => _storeProducts;

  Future<void> initialize({
    required void Function(SubscriptionPlan purchasedPlan) onVerifiedPurchase,
  }) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      _storeAvailable = false;
      return;
    }
    try {
      final iap = InAppPurchase.instance;
      _storeAvailable = await iap
          .isAvailable()
          .timeout(const Duration(seconds: 2), onTimeout: () => false);
      if (!_storeAvailable) return;

      _purchaseSub?.cancel();
      _purchaseSub = iap.purchaseStream.listen((purchases) async {
        for (final purchase in purchases) {
          if (purchase.status == PurchaseStatus.purchased ||
              purchase.status == PurchaseStatus.restored) {
            final plan = purchase.productID == yearlyProductId
                ? SubscriptionPlan.proYearly
                : SubscriptionPlan.proMonthly;
            onVerifiedPurchase(plan);
            if (purchase.pendingCompletePurchase) {
              await iap.completePurchase(purchase);
            }
          }
        }
      });

      final response = await iap.queryProductDetails({
        monthlyProductId,
        yearlyProductId,
      });
      _storeProducts = response.productDetails;
    } catch (_) {
      _storeAvailable = false;
    }
  }

  /// Initiates real StoreKit 2 / Play Billing checkout when store products exist,
  /// otherwise returns false so the UI informs the user cleanly (or lets sandbox test toggle).
  Future<bool> purchasePlan(SubscriptionPlan plan) async {
    if (!_storeAvailable || _storeProducts.isEmpty) {
      return false;
    }
    final targetId = plan == SubscriptionPlan.proYearly
        ? yearlyProductId
        : monthlyProductId;
    final match = _storeProducts.where((p) => p.id == targetId).toList();
    if (match.isEmpty) return false;

    final param = PurchaseParam(productDetails: match.first);
    return InAppPurchase.instance.buyNonConsumable(purchaseParam: param);
  }

  Future<bool> restorePurchases() async {
    if (!_storeAvailable) return false;
    try {
      await InAppPurchase.instance.restorePurchases();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Calculates realistic net profit per subscriber for transparent pricing adjustments.
  static UnitEconomicsEstimate estimateMonthlyEconomics({
    required SubscriptionPlan plan,
    required bool smallBusiness15PercentFee,
    required int avgMonthlyLectureHours,
    required bool useOnDeviceStt,
  }) {
    final monthlyGross =
        plan == SubscriptionPlan.proYearly ? (50000 / 12).round() : 5000;
    final netAfterVat = (monthlyGross / 1.1).round();
    final feeRate = smallBusiness15PercentFee ? 0.15 : 0.30;
    final storeFee = (netAfterVat * feeRate).round();
    final devNet = netAfterVat - storeFee;

    // On-Device STT = 0 KRW + Gemini Flash-Lite ~30 KRW/hour vs Cloud STT ~380 KRW/hour
    final perHourAiCost = useOnDeviceStt ? 30 : 410;
    final aiCost = avgMonthlyLectureHours * perHourAiCost;
    final margin = devNet - aiCost;
    final pct = devNet > 0 ? (margin / devNet) * 100 : 0.0;

    return UnitEconomicsEstimate(
      grossPriceKrw: monthlyGross,
      netAfterVatKrw: netAfterVat,
      storeFeeKrw: storeFee,
      developerNetKrw: devNet,
      estimatedAiCostKrw: aiCost,
      contributionMarginKrw: margin,
      marginPercent: pct,
    );
  }

  void dispose() {
    _purchaseSub?.cancel();
  }
}
