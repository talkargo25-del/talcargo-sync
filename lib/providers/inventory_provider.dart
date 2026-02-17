import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_models.dart';
import '../utils/cloud_sync_config.dart';
import '../services/sync_manager.dart';

class InventoryProvider extends ChangeNotifier {
  List<Merchant> _merchants = [];
  List<Good> _goods = [];
  List<Traveler> _travelers = [];
  List<Good> _receivedGoods = [];
  final SyncManager _syncManager = SyncManager();
  bool _isApplyingRemoteSync = false;
  bool _syncInitialized = false;
  late Future<void> _ready;
  StreamSubscription<dynamic>? _merchantsIstanbulSub;
  StreamSubscription<dynamic>? _merchantsConstantineSub;
  StreamSubscription<dynamic>? _goodsIstanbulSub;
  StreamSubscription<dynamic>? _goodsConstantineSub;
  StreamSubscription<dynamic>? _travelersSub;
  StreamSubscription<dynamic>? _receivedGoodsSub;

  List<Merchant> get merchants => _merchants.where((m) => !m.isDeleted).toList();
  List<Merchant> get deletedMerchants => _merchants.where((m) => m.isDeleted).toList();
  List<Traveler> get travelers => _travelers.where((t) => !t.isDeleted).toList();
  List<Traveler> get deletedTravelers => _travelers.where((t) => t.isDeleted).toList();


  List<Good> get istanbulWarehouse => _goods.where((g) => g.status == 'istanbul').toList();
  List<Good> get algeriaWarehouse => _goods.where((g) => g.status == 'algeria').toList();
  List<Good> get missingGoods => _goods.where((g) => g.status == 'missing').toList();
  List<Good> getTransitGoods() => _goods.where((g) => g.status == 'with_traveler').toList();
  List<Good> get receivedGoods => _receivedGoods;
  List<Good> get allInvoiceGoods => [...getTransitGoods(), ..._receivedGoods];
  Future<void> get ready => _ready;
  bool get isSyncEnabled => _syncManager.isCloudEnabled;
  bool get isSyncConnected => _syncManager.isConnected;
  bool get isSyncing => _syncManager.isSyncing;
  int get pendingSyncChanges => _syncManager.pendingChangesCount;
  DateTime? get lastSyncAt => _syncManager.lastSyncedAt;
  String? get syncLastError => _syncManager.lastError;

  InventoryProvider() {
    _ready = loadData();
  }

  Future<void> retrySyncNow() async {
    await _syncManager.flush();
  }

  @override
  void dispose() {
    _merchantsIstanbulSub?.cancel();
    _merchantsConstantineSub?.cancel();
    _goodsIstanbulSub?.cancel();
    _goodsConstantineSub?.cancel();
    _travelersSub?.cancel();
    _receivedGoodsSub?.cancel();
    unawaited(_syncManager.dispose());
    super.dispose();
  }


  void addMerchant(String name, String phone, {String? customCode, String? date, double totalPaid = 0.0, String warehouse = 'istanbul', String? imageUrl}) {
    String trimmedCode = customCode?.trim() ?? '';
    String merchantCode = trimmedCode.isNotEmpty
        ? trimmedCode
        : "T-${DateTime.now().millisecond}";

    if (trimmedCode.isEmpty && name.trim().isNotEmpty) {

      merchantCode = "T-${name.trim().split(' ').map((e) => e[0]).take(2).join().toUpperCase()}${DateTime.now().millisecond}";
    }

    final merchant = Merchant(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name.trim(),
      phone: phone.trim(),
      code: merchantCode,
      dateAdded: date ?? DateTime.now().toString().split('.')[0],
      totalPaid: totalPaid,
      warehouse: warehouse,
      imageUrl: imageUrl,
    );

    _merchants.add(merchant);
    saveData();
    _syncMerchantToCloud(merchant);
    notifyListeners();
  }


  void updateMerchantFinances(String merchantId, double totalPaid) {
    int index = _merchants.indexWhere((m) => m.id == merchantId);
    if (index != -1) {
      _merchants[index].totalPaid = totalPaid;
      _syncMerchantToCloud(_merchants[index]);
      saveData();
      notifyListeners();
    }
  }

  void updateMerchantImage(String merchantId, String? imageUrl) {
    final index = _merchants.indexWhere((m) => m.id == merchantId);
    if (index != -1) {
      _merchants[index].imageUrl = imageUrl;
      _syncMerchantToCloud(_merchants[index]);
      saveData();
      notifyListeners();
    }
  }

  void deleteMerchant(String merchantId) {

    int index = _merchants.indexWhere((m) => m.id == merchantId);
    if (index != -1) {
      _merchants[index].isDeleted = true;
      _syncMerchantToCloud(_merchants[index]);
      saveData();
      notifyListeners();
    }
  }

  void restoreMerchant(String merchantId) {
    int index = _merchants.indexWhere((m) => m.id == merchantId);
    if (index != -1) {
      _merchants[index].isDeleted = false;
      _syncMerchantToCloud(_merchants[index]);
      saveData();
      notifyListeners();
    }
  }

  void permanentDeleteMerchant(String merchantId) {
    final index = _merchants.indexWhere((m) => m.id == merchantId);
    if (index != -1) {
      final merchant = _merchants[index];
      _merchants.removeAt(index);
      final merchantGoods = getGoodsByMerchant(merchantId);
      for (var good in merchantGoods) {
        Good receivedGood = Good(
          id: good.id,
          name: good.name,
          itemCode: good.itemCode,
          quantity: good.quantity,
          weight: good.weight,
          count: good.count,
          unitPrice: good.unitPrice,
          priceType: good.priceType,
          unit: good.unit,
          status: 'received',
          merchantId: good.merchantId,
          travelerId: good.travelerId,
          note: good.note,
          dateAdded: good.dateAdded,
          dateReceived: DateTime.now().toString().split('.')[0],
          warehouse: good.warehouse,
          imageUrl: good.imageUrl,
        );
        _receivedGoods.add(receivedGood);
        _syncReceivedGoodToCloud(receivedGood);
      }
      _goods.removeWhere((g) => g.merchantId == merchantId);
      _deleteMerchantFromCloud(merchantId, merchant.warehouse);
    }
    saveData();
    notifyListeners();
  }


  void addGood(String name, int qty, double weight, String merchantId, {int count = 0, double unitPrice = 0.0, String priceType = 'weight', String unit = 'kg', String warehouse = 'istanbul', String? imageUrl}) {

    String prefix = name.length >= 2 ? name.substring(0, 2).toUpperCase() : name.toUpperCase();
    String itemCode = "G-$prefix${DateTime.now().millisecond}";

    final good = Good(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      itemCode: itemCode,
      quantity: qty,
      weight: weight,
      count: count,
      unitPrice: unitPrice,
      priceType: priceType,
      status: warehouse == 'istanbul' ? 'istanbul' : 'algeria',
      merchantId: merchantId,
      dateAdded: DateTime.now().toString().split('.')[0],
      warehouse: warehouse,
      imageUrl: imageUrl,
    );

    _goods.add(good);
    saveData();
    _syncGoodToCloud(good);
    notifyListeners();
  }


  List<Good> getGoodsByMerchant(String merchantId) {
    return _goods.where((g) => g.merchantId == merchantId).toList();
  }


  double getMerchantBalance(String merchantId) {
    final index = _merchants.indexWhere((m) => m.id == merchantId);
    if (index == -1) return 0.0;
    final m = _merchants[index];
    final merchantGoods = getGoodsByMerchant(merchantId);
    double total = merchantGoods.fold(0.0, (total, g) => total + g.totalPrice);
    return total - m.totalPaid;
  }


  void updateGood(String goodId, {String? name, int? quantity, double? weight, int? count, double? unitPrice, String? priceType, String? unit, String? imageUrl}) {
    int index = _goods.indexWhere((g) => g.id == goodId);
    if (index != -1) {
      Good original = _goods[index];
      _goods[index] = Good(
        id: original.id,
        name: name ?? original.name,
        itemCode: original.itemCode,
        quantity: quantity ?? original.quantity,
        weight: weight ?? original.weight,
        count: count ?? original.count,
        unitPrice: unitPrice ?? original.unitPrice,
        priceType: priceType ?? original.priceType,
        unit: unit ?? original.unit,
        status: original.status,
        merchantId: original.merchantId,
        travelerId: original.travelerId,
        note: original.note,
        dateAdded: original.dateAdded,
        warehouse: original.warehouse,
        imageUrl: imageUrl ?? original.imageUrl,
      );
      saveData();
      _syncGoodToCloud(_goods[index]);
      notifyListeners();
    }
  }


  void deleteGood(String goodId) {
    final good = _goods.firstWhere((g) => g.id == goodId);
    _goods.removeWhere((g) => g.id == goodId);
    saveData();
    _deleteGoodFromCloud(goodId, good.warehouse);
    notifyListeners();
  }


  void addTraveler(String name, String phone, {String? customCode, String? date, double totalTripPrice = 0.0, double amountPaid = 0.0, String? imageUrl}) {
    String trimmedCode = customCode?.trim() ?? '';
    String travelerCode = trimmedCode.isNotEmpty
        ? trimmedCode
        : "TR-${DateTime.now().millisecond}";

    if (trimmedCode.isEmpty && name.trim().isNotEmpty) {
       travelerCode = "TR-${name.trim().split(' ').map((e) => e[0]).take(2).join().toUpperCase()}${DateTime.now().millisecond}";
    }

    final traveler = Traveler(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      phone: phone,
      code: travelerCode,
      dateAdded: date ?? DateTime.now().toString().split('.')[0],
      totalTripPrice: totalTripPrice,
      amountPaid: amountPaid,
      isDeleted: false,
      imageUrl: imageUrl,
    );

    _travelers.add(traveler);
    saveData();
    _syncTravelerToCloud(traveler);
    notifyListeners();
  }


  void deliverToMerchant(String goodId) {
    int index = _goods.indexWhere((g) => g.id == goodId);
    if (index != -1) {
      _goods[index].status = 'delivered';
      saveData();
      _syncGoodToCloud(_goods[index]);
      notifyListeners();
    }
  }


  void assignToTraveler(String goodId, String travelerId, {int? splitQuantity}) {
    int index = _goods.indexWhere((g) => g.id == goodId);
    if (index != -1) {
      Good original = _goods[index];
      int finalQty = splitQuantity ?? original.quantity;

      if (finalQty <= 0) return;

      if (finalQty < original.quantity) {

        double unitWeight = original.weight / original.quantity;
        double splitWeight = unitWeight * finalQty;


        Good splitGood = Good(
          id: "${DateTime.now().millisecondsSinceEpoch}_split",
          name: original.name,
          itemCode: original.itemCode,
          quantity: finalQty,
          weight: splitWeight,
          count: original.count,
          unitPrice: original.unitPrice,
          priceType: original.priceType,
          unit: original.unit,
          status: 'with_traveler',
          merchantId: original.merchantId,
          travelerId: travelerId,
          note: original.note,
          dateAdded: original.dateAdded,
        );


        _goods[index] = Good(
          id: original.id,
          name: original.name,
          itemCode: original.itemCode,
          quantity: original.quantity - finalQty,
          weight: original.weight - splitWeight,
          unitPrice: original.unitPrice,
          priceType: original.priceType,
          unit: original.unit,
          status: original.status,
          merchantId: original.merchantId,
          travelerId: original.travelerId,
          note: original.note,
          dateAdded: original.dateAdded,
        );

        _goods.add(splitGood);
        _syncGoodToCloud(splitGood);
        _syncGoodToCloud(_goods[index]);
      } else {

        _goods[index].status = 'with_traveler';
        _goods[index].travelerId = travelerId;
        _syncGoodToCloud(_goods[index]);
      }

      saveData();
      notifyListeners();
    }
  }


  void receiveInAlgeria(String goodId) {
    int index = _goods.indexWhere((g) => g.id == goodId);
    if (index != -1) {
      Good original = _goods[index];

      Good receivedGood = Good(
        id: original.id,
        name: original.name,
        itemCode: original.itemCode,
        quantity: original.quantity,
        weight: original.weight,
        count: original.count,
        unitPrice: original.unitPrice,
        priceType: original.priceType,
        unit: original.unit,
        status: 'received',
        merchantId: original.merchantId,
        travelerId: original.travelerId,
        note: original.note,
        dateAdded: original.dateAdded,
        dateReceived: DateTime.now().toString().split('.')[0],
      );
      _receivedGoods.add(receivedGood);
      _syncReceivedGoodToCloud(receivedGood);


      _goods[index].status = 'algeria';
      _syncGoodToCloud(_goods[index]);
      saveData();
      notifyListeners();
    }
  }


  void receiveFromTraveler(String goodId, {int? receivedQuantity}) {
    int index = _goods.indexWhere((g) => g.id == goodId);
    if (index != -1) {
      Good original = _goods[index];
      int finalReceived = receivedQuantity ?? original.quantity;

      if (finalReceived < 0) return;

      if (finalReceived < original.quantity) {

        double unitWeight = original.weight / original.quantity;
        double receivedWeight = unitWeight * finalReceived;


        if (finalReceived > 0) {
          _goods.add(Good(
            id: "${original.id}_rec_${DateTime.now().millisecond}",
            name: original.name,
            itemCode: original.itemCode,
            quantity: finalReceived,
            weight: receivedWeight,
            count: original.count,
            unitPrice: original.unitPrice,
            priceType: original.priceType,
            unit: original.unit,
            status: 'algeria',
            merchantId: original.merchantId,
            travelerId: original.travelerId,
            note: original.note,
            dateAdded: original.dateAdded,
          ));
        }


        _goods.add(Good(
          id: "${original.id}_miss_${DateTime.now().millisecond}",
          name: "${original.name} (Missing)",
          itemCode: original.itemCode,
          quantity: original.quantity - finalReceived,
          weight: original.weight - receivedWeight,
          count: original.count,
          unitPrice: original.unitPrice,
          priceType: original.priceType,
          unit: original.unit,
          status: 'missing',
          merchantId: original.merchantId,
          travelerId: original.travelerId,
          note: "Quantity shortage upon receipt",
          dateAdded: original.dateAdded,
        ));

        _goods.removeAt(index);
      } else {

        _goods[index].status = 'algeria';
        _syncGoodToCloud(_goods[index]);
      }

      saveData();
      notifyListeners();
    }
  }


  void updateTravelerFinances(String travelerId, double totalPrice, double paid) {
    int index = _travelers.indexWhere((t) => t.id == travelerId);
    if (index != -1) {
      _travelers[index].totalTripPrice = totalPrice;
      _travelers[index].amountPaid = paid;
      _syncTravelerToCloud(_travelers[index]);
      saveData();
      notifyListeners();
    }
  }

  void updateTravelerImage(String travelerId, String? imageUrl) {
    final index = _travelers.indexWhere((t) => t.id == travelerId);
    if (index != -1) {
      _travelers[index].imageUrl = imageUrl;
      _syncTravelerToCloud(_travelers[index]);
      saveData();
      notifyListeners();
    }
  }

  void deleteTraveler(String travelerId) {
    int index = _travelers.indexWhere((t) => t.id == travelerId);
    if (index != -1) {
      _travelers[index].isDeleted = true;
      _syncTravelerToCloud(_travelers[index]);
      saveData();
      notifyListeners();
    }
  }

  void restoreTraveler(String travelerId) {
    int index = _travelers.indexWhere((t) => t.id == travelerId);
    if (index != -1) {
      _travelers[index].isDeleted = false;
      _syncTravelerToCloud(_travelers[index]);
      saveData();
      notifyListeners();
    }
  }

  void permanentDeleteTraveler(String travelerId) {
    _travelers.removeWhere((t) => t.id == travelerId);

    for (var g in _goods.where((g) => g.travelerId == travelerId)) {
      g.travelerId = null;
      if (g.status == 'with_traveler') {
        g.status = 'istanbul';
      }
      _syncGoodToCloud(g);
    }
    _deleteTravelerFromCloud(travelerId);
    saveData();
    notifyListeners();
  }


  List<Good> getGoodsByTraveler(String travelerId) {
    return _goods.where((g) => g.travelerId == travelerId).toList();
  }


  void updateGoodNote(String goodId, String note) {
    int index = _goods.indexWhere((g) => g.id == goodId);
    if (index != -1) {
      _goods[index].note = note;
      saveData();
      _syncGoodToCloud(_goods[index]);
      notifyListeners();
    }
  }


  void confirmInventory(String goodId) {
    int index = _receivedGoods.indexWhere((g) => g.id == goodId);
    if (index != -1) {
      _receivedGoods[index].status = 'inventoried';
      _receivedGoods[index].dateInventoried = DateTime.now().toString().split('.')[0];
      _syncReceivedGoodToCloud(_receivedGoods[index]);
      saveData();
      notifyListeners();
    }
  }


  void confirmAllInventory() {
    for (var i = 0; i < _receivedGoods.length; i++) {
      if (_receivedGoods[i].status != 'inventoried') {
        _receivedGoods[i].status = 'inventoried';
        _receivedGoods[i].dateInventoried = DateTime.now().toString().split('.')[0];
        _syncReceivedGoodToCloud(_receivedGoods[i]);
      }
    }
    saveData();
    notifyListeners();
  }


  void clearReceivedGoods() {
    _receivedGoods.clear();
    saveData();
    notifyListeners();
  }


  void deleteReceivedGood(String goodId) {
    _receivedGoods.removeWhere((g) => g.id == goodId);
    _deleteReceivedGoodFromCloud(goodId);
    saveData();
    notifyListeners();
  }


  Future<void> saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('merchants', jsonEncode(_merchants.map((m) => m.toJson()).toList()));
    await prefs.setString('goods', jsonEncode(_goods.map((g) => g.toJson()).toList()));
    await prefs.setString('travelers', jsonEncode(_travelers.map((t) => t.toJson()).toList()));
    await prefs.setString('receivedGoods', jsonEncode(_receivedGoods.map((g) => g.toJson()).toList()));

    if (CloudSyncConfig.isCloudEnabled && _syncInitialized && !_isApplyingRemoteSync) {
      await _syncManager.enqueueFullState(_exportSyncState());
    }
  }

  Future<void> loadData() async {
    final prefs = await SharedPreferences.getInstance();
    String? m = prefs.getString('merchants');
    String? g = prefs.getString('goods');
    String? t = prefs.getString('travelers');
    String? r = prefs.getString('receivedGoods');

    if (m != null && _merchants.isEmpty) {
      _merchants = (jsonDecode(m) as List).map((x) => Merchant.fromJson(x)).toList();
    }
    if (g != null && _goods.isEmpty) {
      _goods = (jsonDecode(g) as List).map((x) => Good.fromJson(x)).toList();
    }
    if (t != null && _travelers.isEmpty) {
      _travelers = (jsonDecode(t) as List).map((x) => Traveler.fromJson(x)).toList();
    }
    if (r != null && _receivedGoods.isEmpty) {
      _receivedGoods = (jsonDecode(r) as List).map((x) => Good.fromJson(x)).toList();
    }

    if (CloudSyncConfig.isCloudEnabled) {
      await _initializeSync();
    }
    notifyListeners();
  }

  Future<void> _initializeSync() async {
    if (_syncInitialized) return;
    await _syncManager.initialize(
      onRemoteChange: _applyRemoteChange,
      onRemoteState: _applyRemoteState,
      onConflict: (entityKey, localChange, remoteChange) async {
        debugPrint('Sync conflict on $entityKey. Keeping latest change by version.');
      },
      onStatusChanged: () {
        if (!_isApplyingRemoteSync) {
          notifyListeners();
        }
      },
    );
    _syncInitialized = true;
  }

  Map<String, dynamic> _exportSyncState() {
    return {
      'merchants': _merchants.map((m) => m.toJson()).toList(),
      'goods': _goods.map((g) => g.toJson()).toList(),
      'travelers': _travelers.map((t) => t.toJson()).toList(),
      'receivedGoods': _receivedGoods.map((g) => g.toJson()).toList(),
    };
  }

  Future<void> _applyRemoteState(Map<String, dynamic> state) async {
    _isApplyingRemoteSync = true;
    try {
      final merchants = (state['merchants'] as List<dynamic>? ?? <dynamic>[])
          .whereType<Map>()
          .map((e) => Merchant.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final goods = (state['goods'] as List<dynamic>? ?? <dynamic>[])
          .whereType<Map>()
          .map((e) => Good.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final travelers = (state['travelers'] as List<dynamic>? ?? <dynamic>[])
          .whereType<Map>()
          .map((e) => Traveler.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final receivedGoods = (state['receivedGoods'] as List<dynamic>? ?? <dynamic>[])
          .whereType<Map>()
          .map((e) => Good.fromJson(Map<String, dynamic>.from(e)))
          .toList();

      _merchants = merchants;
      _goods = goods;
      _travelers = travelers;
      _receivedGoods = receivedGoods;

      await saveData();
      notifyListeners();
    } finally {
      _isApplyingRemoteSync = false;
    }
  }

  Future<void> _applyRemoteChange(Map<String, dynamic> change) async {
    _isApplyingRemoteSync = true;
    try {
      final type = (change['type'] ?? '').toString();
      if (type == 'full_state' && change['state'] is Map<String, dynamic>) {
        await _applyRemoteState(change['state'] as Map<String, dynamic>);
        return;
      }

      final collection = (change['collection'] ?? '').toString();
      final id = (change['id'] ?? '').toString();
      if (collection.isEmpty || id.isEmpty) return;

      if (type == 'delete') {
        switch (collection) {
          case 'merchants':
            _merchants.removeWhere((m) => m.id == id);
            break;
          case 'goods':
            _goods.removeWhere((g) => g.id == id);
            break;
          case 'travelers':
            _travelers.removeWhere((t) => t.id == id);
            break;
          case 'receivedGoods':
            _receivedGoods.removeWhere((g) => g.id == id);
            break;
        }
      } else {
        final payload = Map<String, dynamic>.from(change['payload'] as Map? ?? {});
        switch (collection) {
          case 'merchants':
            final item = Merchant.fromJson(payload);
            final index = _merchants.indexWhere((m) => m.id == id && m.warehouse == item.warehouse);
            if (index == -1) {
              _merchants.add(item);
            } else {
              _merchants[index] = item;
            }
            break;
          case 'goods':
            final item = Good.fromJson(payload);
            final index = _goods.indexWhere((g) => g.id == id && g.warehouse == item.warehouse);
            if (index == -1) {
              _goods.add(item);
            } else {
              _goods[index] = item;
            }
            break;
          case 'travelers':
            final item = Traveler.fromJson(payload);
            final index = _travelers.indexWhere((t) => t.id == id);
            if (index == -1) {
              _travelers.add(item);
            } else {
              _travelers[index] = item;
            }
            break;
          case 'receivedGoods':
            final item = Good.fromJson(payload);
            final index = _receivedGoods.indexWhere((g) => g.id == id);
            if (index == -1) {
              _receivedGoods.add(item);
            } else {
              _receivedGoods[index] = item;
            }
            break;
        }
      }

      await saveData();
      notifyListeners();
    } finally {
      _isApplyingRemoteSync = false;
    }
  }


  // ignore: unused_element
  Future<void> _loadFromCloudStore() async {
    if (!CloudSyncConfig.isCloudEnabled) return;
    try {
      final firestore = CloudSyncConfig.firestore;


      final merchantSnapshot = await firestore.collection('warehouses').doc('istanbul').collection('merchants').get();
      _merchants = merchantSnapshot.docs.map((doc) => Merchant.fromJson(doc.data())).toList();

      final constantineMerchantSnapshot = await firestore.collection('warehouses').doc('constantine').collection('merchants').get();
      _merchants.addAll(constantineMerchantSnapshot.docs.map((doc) => Merchant.fromJson(doc.data())));


      final goodSnapshot = await firestore.collection('warehouses').doc('istanbul').collection('goods').get();
      _goods = goodSnapshot.docs.map((doc) => Good.fromJson(doc.data())).toList();

      final constantineGoodSnapshot = await firestore.collection('warehouses').doc('constantine').collection('goods').get();
      _goods.addAll(constantineGoodSnapshot.docs.map((doc) => Good.fromJson(doc.data())));


      final travelerSnapshot = await firestore.collection('travelers').get();
      _travelers = travelerSnapshot.docs.map((doc) => Traveler.fromJson(doc.data())).toList();


      final receivedSnapshot = await firestore.collection('warehouses').doc('constantine').collection('receivedGoods').get();
      _receivedGoods = receivedSnapshot.docs.map((doc) => Good.fromJson(doc.data())).toList();

    } catch (e) {

      debugPrint('Error loading from CloudStore: $e');
    }
  }


  // ignore: unused_element
  void _startRealtimeSync() {
    if (!CloudSyncConfig.isCloudEnabled) return;

    final firestore = CloudSyncConfig.firestore;

    _merchantsIstanbulSub?.cancel();
    _merchantsIstanbulSub = firestore
        .collection('warehouses')
        .doc('istanbul')
        .collection('merchants')
        .snapshots()
        .listen((snapshot) {
      _applyMerchantSnapshot(snapshot);
    });

    _merchantsConstantineSub?.cancel();
    _merchantsConstantineSub = firestore
        .collection('warehouses')
        .doc('constantine')
        .collection('merchants')
        .snapshots()
        .listen((snapshot) {
      _applyMerchantSnapshot(snapshot);
    });

    _goodsIstanbulSub?.cancel();
    _goodsIstanbulSub = firestore
        .collection('warehouses')
        .doc('istanbul')
        .collection('goods')
        .snapshots()
        .listen((snapshot) {
      _applyGoodSnapshot(snapshot);
    });

    _goodsConstantineSub?.cancel();
    _goodsConstantineSub = firestore
        .collection('warehouses')
        .doc('constantine')
        .collection('goods')
        .snapshots()
        .listen((snapshot) {
      _applyGoodSnapshot(snapshot);
    });

    _travelersSub?.cancel();
    _travelersSub = firestore.collection('travelers').snapshots().listen((snapshot) {
      _applyTravelerSnapshot(snapshot);
    });

    _receivedGoodsSub?.cancel();
    _receivedGoodsSub = firestore
        .collection('warehouses')
        .doc('constantine')
        .collection('receivedGoods')
        .snapshots()
        .listen((snapshot) {
      _applyReceivedGoodSnapshot(snapshot);
    });
  }

  void _applyMerchantSnapshot(dynamic snapshot) {
    var changed = false;
    for (final change in snapshot.docChanges) {
      final item = Merchant.fromJson(change.doc.data()!);
      final index = _merchants.indexWhere((m) => m.id == item.id && m.warehouse == item.warehouse);
      if (change.type.toString().contains('removed')) {
        if (index != -1) {
          _merchants.removeAt(index);
          changed = true;
        }
      } else if (index == -1) {
        _merchants.add(item);
        changed = true;
      } else {
        _merchants[index] = item;
        changed = true;
      }
    }
    if (changed) {
      saveData();
      notifyListeners();
    }
  }

  void _applyGoodSnapshot(dynamic snapshot) {
    var changed = false;
    for (final change in snapshot.docChanges) {
      final item = Good.fromJson(change.doc.data()!);
      final index = _goods.indexWhere((g) => g.id == item.id && g.warehouse == item.warehouse);
      if (change.type.toString().contains('removed')) {
        if (index != -1) {
          _goods.removeAt(index);
          changed = true;
        }
      } else if (index == -1) {
        _goods.add(item);
        changed = true;
      } else {
        _goods[index] = item;
        changed = true;
      }
    }
    if (changed) {
      saveData();
      notifyListeners();
    }
  }

  void _applyTravelerSnapshot(dynamic snapshot) {
    var changed = false;
    for (final change in snapshot.docChanges) {
      final item = Traveler.fromJson(change.doc.data()!);
      final index = _travelers.indexWhere((t) => t.id == item.id);
      if (change.type.toString().contains('removed')) {
        if (index != -1) {
          _travelers.removeAt(index);
          changed = true;
        }
      } else if (index == -1) {
        _travelers.add(item);
        changed = true;
      } else {
        _travelers[index] = item;
        changed = true;
      }
    }
    if (changed) {
      saveData();
      notifyListeners();
    }
  }

  void _applyReceivedGoodSnapshot(dynamic snapshot) {
    var changed = false;
    for (final change in snapshot.docChanges) {
      final item = Good.fromJson(change.doc.data()!);
      final index = _receivedGoods.indexWhere((g) => g.id == item.id);
      if (change.type.toString().contains('removed')) {
        if (index != -1) {
          _receivedGoods.removeAt(index);
          changed = true;
        }
      } else if (index == -1) {
        _receivedGoods.add(item);
        changed = true;
      } else {
        _receivedGoods[index] = item;
        changed = true;
      }
    }
    if (changed) {
      saveData();
      notifyListeners();
    }
  }


  Future<void> _syncMerchantToCloud(Merchant merchant) async {
    await _syncManager.enqueueEntityUpsert(
      collection: 'merchants',
      id: merchant.id,
      payload: merchant.toJson(),
    );
  }

  Future<void> _syncGoodToCloud(Good good) async {
    await _syncManager.enqueueEntityUpsert(
      collection: 'goods',
      id: good.id,
      payload: good.toJson(),
    );
  }

  Future<void> _syncTravelerToCloud(Traveler traveler) async {
    await _syncManager.enqueueEntityUpsert(
      collection: 'travelers',
      id: traveler.id,
      payload: traveler.toJson(),
    );
  }

  Future<void> _syncReceivedGoodToCloud(Good good) async {
    await _syncManager.enqueueEntityUpsert(
      collection: 'receivedGoods',
      id: good.id,
      payload: good.toJson(),
    );
  }

  Future<void> _deleteMerchantFromCloud(String merchantId, String warehouse) async {
    await _syncManager.enqueueEntityDelete(
      collection: 'merchants',
      id: merchantId,
      warehouse: warehouse,
    );
  }

  Future<void> _deleteGoodFromCloud(String goodId, String warehouse) async {
    await _syncManager.enqueueEntityDelete(
      collection: 'goods',
      id: goodId,
      warehouse: warehouse,
    );
  }

  Future<void> _deleteTravelerFromCloud(String travelerId) async {
    await _syncManager.enqueueEntityDelete(
      collection: 'travelers',
      id: travelerId,
    );
  }

  Future<void> _deleteReceivedGoodFromCloud(String goodId) async {
    await _syncManager.enqueueEntityDelete(
      collection: 'receivedGoods',
      id: goodId,
      warehouse: 'constantine',
    );
  }
}

