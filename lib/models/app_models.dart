// lib/models/app_models.dart

class Merchant {
  final String id;
  final String name;
  final String phone;
  final String code;
  final String dateAdded; // تاريخ وضع السلع
  double totalPaid;      // المبلغ المدفوع
  bool isDeleted;       // للحذف الناعم
  String warehouse;     // المخزن (istanbul أو constantine)
  String? imageUrl;     // رابط الصورة في التخزين السحابي

  Merchant({
    required this.id,
    required this.name,
    required this.phone,
    required this.code,
    required this.dateAdded,
    this.totalPaid = 0.0,
    this.isDeleted = false,
    this.warehouse = 'istanbul',
    this.imageUrl,
  });

  Map<String, dynamic> toJson() => {
    'id': id, 'name': name, 'phone': phone, 'code': code,
    'dateAdded': dateAdded, 'totalPaid': totalPaid, 'isDeleted': isDeleted, 'warehouse': warehouse, 'imageUrl': imageUrl
  };

  factory Merchant.fromJson(Map<String, dynamic> json) => Merchant(
    id: json['id'], name: json['name'], phone: json['phone'], code: json['code'],
    dateAdded: json['dateAdded'] ?? DateTime.now().toString(),
    totalPaid: (json['totalPaid'] as num?)?.toDouble() ?? 0.0,
    isDeleted: json['isDeleted'] ?? false,
    warehouse: json['warehouse'] ?? 'istanbul',
    imageUrl: json['imageUrl'],
  );
}

class Good {
  final String id;
  final String name;
  final String itemCode; // كود خاص بكل نوع من السلع
  final int quantity;
  final double weight;
  final int count; // عدد القطع
  final double unitPrice; // ثمن الوحدة (بالوزن أو العدد أو الكمية)
  final String priceType; // 'weight' أو 'quantity' أو 'count'
  final String unit; // وحدة القياس (مثل 'kg' للكيلوغرام)
  String status; // istanbul, with_traveler, algeria, delivered, received, inventoried
  final String merchantId;
  String? travelerId;
  String? note; // ملاحظة إضافية
  final String dateAdded; // تاريخ الإضافة
  String? dateReceived; // تاريخ الاستلام
  String? dateInventoried; // تاريخ الجرد
  String warehouse; // المخزن (istanbul أو constantine)
  String? imageUrl; // رابط الصورة في التخزين السحابي

  Good({
    required this.id,
    required this.name,
    required this.itemCode,
    required this.quantity,
    required this.weight,
    this.count = 0,
    this.unitPrice = 0.0,
    this.priceType = 'weight',
    this.unit = 'kg',
    required this.status,
    required this.merchantId,
    this.travelerId,
    this.note,
    required this.dateAdded,
    this.dateReceived,
    this.dateInventoried,
    this.warehouse = 'istanbul',
    this.imageUrl,
  });

  double get totalPrice {
    switch (priceType) {
      case 'weight':
        return weight * unitPrice;
      case 'quantity':
        return quantity * unitPrice;
      case 'count':
        return count * unitPrice;
      default:
        return 0.0;
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id, 'name': name, 'itemCode': itemCode, 'quantity': quantity,
    'weight': weight, 'count': count, 'unitPrice': unitPrice, 'priceType': priceType,
    'unit': unit, 'status': status, 'merchantId': merchantId, 'travelerId': travelerId, 'note': note, 'dateAdded': dateAdded,
    'dateReceived': dateReceived, 'dateInventoried': dateInventoried, 'warehouse': warehouse, 'imageUrl': imageUrl
  };

  factory Good.fromJson(Map<String, dynamic> json) => Good(
    id: json['id'], name: json['name'], itemCode: json['itemCode'] ?? "CODE-UNK",
    quantity: json['quantity'], weight: (json['weight'] as num).toDouble(),
    unitPrice: (json['unitPrice'] as num?)?.toDouble() ?? 0.0,
    priceType: json['priceType'] ?? 'weight',
    unit: json['unit'] ?? 'kg',
    status: json['status'], merchantId: json['merchantId'], travelerId: json['travelerId'],
    note: json['note'],
    dateAdded: json['dateAdded'] ?? DateTime.now().toString(),
    dateReceived: json['dateReceived'],
    dateInventoried: json['dateInventoried'],
    warehouse: json['warehouse'] ?? 'istanbul',
    imageUrl: json['imageUrl'],
  );
}

class Traveler {
  final String id;
  final String name;
  final String phone;
  final String code;
  final String dateAdded;
  double totalTripPrice; // السعر المتفق عليه للرحلة
  double amountPaid;    // المال المدفوع
  bool isDeleted;       // للحذف الناعم
  String? imageUrl;     // رابط الصورة في التخزين السحابي
  // المتبقي يحسب آلياً: totalTripPrice - amountPaid

  Traveler({
    required this.id,
    required this.name,
    required this.phone,
    required this.code,
    required this.dateAdded,
    this.totalTripPrice = 0.0,
    this.amountPaid = 0.0,
    this.isDeleted = false,
    this.imageUrl,
  });

  double get remainingBalance => totalTripPrice - amountPaid;

  Map<String, dynamic> toJson() => {
    'id': id, 'name': name, 'phone': phone, 'code': code, 'dateAdded': dateAdded,
    'totalTripPrice': totalTripPrice, 'amountPaid': amountPaid, 'isDeleted': isDeleted, 'imageUrl': imageUrl
  };

  factory Traveler.fromJson(Map<String, dynamic> json) => Traveler(
    id: json['id'], name: json['name'], phone: json['phone'], code: json['code'],
    dateAdded: json['dateAdded'] ?? DateTime.now().toString(),
    totalTripPrice: (json['totalTripPrice'] as num?)?.toDouble() ?? 0.0,
    amountPaid: (json['amountPaid'] as num?)?.toDouble() ?? 0.0,
    isDeleted: json['isDeleted'] ?? false,
    imageUrl: json['imageUrl'],
  );
}

class User {
  final String id;
  final String username;
  final String password;
  final String email;
  final String phoneNumber;

  User({
    required this.id,
    required this.username,
    required this.password,
    required this.email,
    required this.phoneNumber,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    'password': password,
    'email': email,
    'phoneNumber': phoneNumber,
  };

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'],
    username: json['username'],
    password: json['password'],
    email: json['email'],
    phoneNumber: json['phoneNumber'],
  );
}
