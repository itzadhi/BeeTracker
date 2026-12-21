import 'dart:async';

/// Lightweight product descriptor for support/donation UI without Apple StoreKit.
class DonationProduct {
  const DonationProduct({
    required this.id,
    required this.title,
    required this.description,
    required this.price,
    required this.rawPrice,
    required this.currencyCode,
  });

  final String id;
  final String title;
  final String description;
  final String price;
  final double rawPrice;
  final String currencyCode;
}

/// Support/donation service stub for Android-first BeeTracker.
///
/// StoreKit / Apple IAP has been removed for Android optimization.
class DonationService {
  static final DonationService _instance = DonationService._internal();
  factory DonationService() => _instance;
  DonationService._internal();

  final _successController = StreamController<String>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  Stream<String> get onSuccess => _successController.stream;
  Stream<String> get onError => _errorController.stream;

  Future<bool> initialize() async => false;

  Future<List<DonationProduct>> queryProducts() async => const [];

  Future<bool> donate(DonationProduct product) async => false;

  void dispose() {
    _successController.close();
    _errorController.close();
  }
}
