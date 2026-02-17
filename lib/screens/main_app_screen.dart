import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:io';
import '../providers/inventory_provider.dart';
import '../providers/auth_provider.dart';
import '../models/app_models.dart';
import '../utils/cloud_sync_config.dart';
import 'change_credentials_screen.dart';
import '../utils/ui_utils.dart' as utils;
import 'received_invoice_screen.dart';


class _SavedImageRef {
  final String localPath;
  final String imageRef;

  const _SavedImageRef({
    required this.localPath,
    required this.imageRef,
  });
}

Future<String> _persistImageFile(String sourcePath) async {
  final docsDir = await getApplicationDocumentsDirectory();
  final imagesDir = Directory('${docsDir.path}/entity_images');
  if (!await imagesDir.exists()) {
    await imagesDir.create(recursive: true);
  }

  final ext = sourcePath.split('.').last.trim().toLowerCase();
  final safeExt = ext.isEmpty ? 'jpg' : ext;
  final targetPath = '${imagesDir.path}/img_${DateTime.now().millisecondsSinceEpoch}.$safeExt';
  final savedFile = await File(sourcePath).copy(targetPath);
  return savedFile.path;
}

Future<_SavedImageRef> _saveImageForSync(String sourcePath, String folder) async {
  String localPath = sourcePath;
  try {
    localPath = await _persistImageFile(sourcePath);
  } catch (_) {
    return _SavedImageRef(localPath: sourcePath, imageRef: sourcePath);
  }

  try {
    if (!CloudSyncConfig.isCloudEnabled) {
      return _SavedImageRef(localPath: localPath, imageRef: localPath);
    }

    const cloudName = 'dfoqjv8np';
    const uploadPreset = 'talcargo_unsigned';
    final endpoint = Uri.parse('https://api.cloudinary.com/v1_1/$cloudName/image/upload');

    final request = http.MultipartRequest('POST', endpoint)
      ..fields['upload_preset'] = uploadPreset
      ..fields['folder'] = folder
      ..files.add(await http.MultipartFile.fromPath('file', localPath));

    final response = await request.send();
    final body = await response.stream.bytesToString();
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(body) as Map<String, dynamic>;
      final secureUrl = data['secure_url'] as String?;
      if (secureUrl != null && secureUrl.isNotEmpty) {
        return _SavedImageRef(localPath: localPath, imageRef: secureUrl);
      }
    }

    return _SavedImageRef(localPath: localPath, imageRef: localPath);
  } catch (_) {
    // If cloud upload fails, keep using the persisted local copy.
    return _SavedImageRef(localPath: localPath, imageRef: localPath);
  }
}

Future<String?> _pickAndSaveEntityImage(BuildContext context, String folder) async {
  final picker = ImagePicker();
  final source = await showDialog<ImageSource>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text("اختيار مصدر الصورة"),
      content: const Text("اختر من المعرض أو الكاميرا"),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, ImageSource.gallery),
          child: const Text("المعرض"),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, ImageSource.camera),
          child: const Text("الكاميرا"),
        ),
      ],
    ),
  );

  if (source == null) return null;
  final pickedFile = await picker.pickImage(source: source);
  if (pickedFile == null) return null;
  final saved = await _saveImageForSync(pickedFile.path, folder);
  return saved.imageRef;
}

ImageProvider _imageProviderFromPath(String path) {
  final lower = path.toLowerCase();
  final isNetwork = lower.startsWith('http://') || lower.startsWith('https://');
  if (isNetwork) {
    return NetworkImage(path);
  }
  return FileImage(File(path));
}

void _showImagePreviewDialog(BuildContext context, String title, String imageUrl) {
  showDialog(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 500),
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Image(
                  image: _imageProviderFromPath(imageUrl),
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text("تعذر عرض الصورة"),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _buildEntityAvatar({
  required String title,
  String? imageUrl,
  required Color bgColor,
  required Color fgColor,
  IconData fallbackIcon = Icons.person,
  double radius = 30,
  bool preferInitial = true,
}) {
  final resolvedImageUrl = imageUrl?.trim();
  if (resolvedImageUrl != null && resolvedImageUrl.isNotEmpty) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: bgColor,
      child: ClipOval(
        child: Image(
          image: _imageProviderFromPath(resolvedImageUrl),
          width: radius * 2,
          height: radius * 2,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Icon(fallbackIcon, color: fgColor),
        ),
      ),
    );
  }

  final initial = title.trim().isNotEmpty ? title.trim()[0].toUpperCase() : "?";
  return CircleAvatar(
    radius: radius,
    backgroundColor: bgColor,
    child: preferInitial
        ? Text(
            initial,
            style: TextStyle(
              color: fgColor,
              fontWeight: FontWeight.bold,
              fontSize: radius * 0.75,
            ),
          )
        : Icon(fallbackIcon, color: fgColor),
  );
}

// --- 1. شاشة التجار (قائمة + زر إضافة) ---
class MerchantDashboard extends StatelessWidget {
  const MerchantDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    final inventory = context.watch<InventoryProvider>();
    return Scaffold(
      appBar: AppBar(
        title: const Text("T.A.L. KARGOO - التجار", style: TextStyle(fontWeight: FontWeight.bold)), 
        centerTitle: true, 
        backgroundColor: Colors.green[800], 
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_sweep),
            tooltip: "سلة المحذوفات",
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MerchantTrashScreen())),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: ElevatedButton.icon(
              onPressed: () => _showAddMerchant(context),
              icon: const Icon(Icons.person_add),
              label: const Text("إضافة تاجر جديد", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green[800],
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 55),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          Expanded(
            child: inventory.merchants.isEmpty
                ? const Center(child: Text("لا يوجد تجار حالياً", style: TextStyle(fontSize: 16, color: Colors.grey)))
                : ListView.builder(
                    itemCount: inventory.merchants.length,
                    itemBuilder: (context, index) {
                      final m = inventory.merchants[index];
                      return Card(
                        elevation: 3,
                        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                        child: ListTile(
                          contentPadding: const EdgeInsets.all(12),
                          leading: GestureDetector(
                            onTap: m.imageUrl != null && m.imageUrl!.trim().isNotEmpty
                                ? () => _showImagePreviewDialog(context, m.name, m.imageUrl!)
                                : null,
                            child: _buildEntityAvatar(
                              title: m.name,
                              imageUrl: m.imageUrl,
                              bgColor: Colors.green[50]!,
                              fgColor: Colors.green[900]!,
                            ),
                          ),
                          title: Text(m.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 4),
                              Text("الكود: ${m.code}", style: TextStyle(color: Colors.green[900], fontWeight: FontWeight.w600)),
                              Text("تاريخ التسليم: ${m.dateAdded.split(' ')[0]}"),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  _infoChip("مدفوع: ${m.totalPaid}", Colors.green),
                                  const SizedBox(width: 8),
                                  _infoChip("متبقي: ${inventory.getMerchantBalance(m.id)}", Colors.red),
                                ],
                              ),
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.delete, color: Colors.red),
                                onPressed: () => utils.showDeleteConfirm(context, "التاجر", m.name, () {
                                  context.read<InventoryProvider>().deleteMerchant(m.id);
                                }),
                              ),
                              const Icon(Icons.arrow_forward_ios, color: Colors.green, size: 16),
                            ],
                          ),
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MerchantDetails(merchant: m))),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _infoChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color.withAlpha(25), borderRadius: BorderRadius.circular(6), border: Border.all(color: color.withAlpha(128))),
      child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold)),
    );
  }

  void _showAddMerchant(BuildContext context) {
    final nameC = TextEditingController();
    final phoneC = TextEditingController();
    final codeC = TextEditingController();
    DateTime selectedDate = DateTime.now();
    File? selectedImage;
    String? imageUrl;
    bool isUploadingImage = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
        title: const Text("إضافة تاجر جديد"),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameC, decoration: const InputDecoration(labelText: "اسم التاجر", border: OutlineInputBorder())),
              const SizedBox(height: 10),
              TextField(controller: phoneC, decoration: const InputDecoration(labelText: "رقم الهاتف", border: OutlineInputBorder()), keyboardType: TextInputType.phone),
              const SizedBox(height: 10),
              TextField(controller: codeC, decoration: const InputDecoration(labelText: "كود التاجر (اختياري)", border: OutlineInputBorder(), hintText: "سيتم توليده آلياً إذا ترك فارغاً")),
              const SizedBox(height: 10),
              ListTile(
                title: Text("تاريخ التسليم: ${selectedDate.toString().split(' ')[0]}"),
                trailing: const Icon(Icons.calendar_today),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Colors.grey)),
                onTap: () async {
                  final d = await showDatePicker(context: context, initialDate: selectedDate, firstDate: DateTime(2020), lastDate: DateTime(2030));
                  if (d != null) {
                    setState(() => selectedDate = d);
                  }
                },
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: () async {
                  if (isUploadingImage) return;
                  try {
                    final picker = ImagePicker();
                    final source = await showDialog<ImageSource>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text("اختيار مصدر الصورة"),
                        content: const Text("اختر من المعرض أو الكاميرا"),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, ImageSource.gallery),
                            child: const Text("المعرض"),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, ImageSource.camera),
                            child: const Text("الكاميرا"),
                          ),
                        ],
                      ),
                    );

                    if (source != null) {
                      final pickedFile = await picker.pickImage(source: source);
                      if (pickedFile != null) {
                        setState(() {
                          selectedImage = File(pickedFile.path);
                          isUploadingImage = true;
                        });
                        
                        // Auto upload
                        try {
                          final saved = await _saveImageForSync(pickedFile.path, 'merchants');
                          setState(() {
                            selectedImage = File(saved.localPath);
                            imageUrl = saved.imageRef;
                            isUploadingImage = false;
                          });
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text("تم رفع الصورة بنجاح")));
                          }
                        } catch (e) {
                          setState(() => isUploadingImage = false);
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text("خطأ في رفع الصورة: $e")));
                          }
                        }
                      }
                    }
                  } catch (e) {
                    setState(() => isUploadingImage = false);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("خطأ في اختيار الصورة: $e")));
                  }
                },
                icon: const Icon(Icons.image),
                label: const Text("إضافة صورة"),
              ),
              if (isUploadingImage)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text("جاري رفع الصورة..."),
                ),
              if (selectedImage != null)
                Column(
                  children: [
                    const SizedBox(height: 10),
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        Image.file(selectedImage!, height: 100, width: 100, fit: BoxFit.cover),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("إلغاء")),
          ElevatedButton(
            onPressed: () {
              if (isUploadingImage) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("انتظر حتى يكتمل رفع الصورة")));
                return;
              }
              if (nameC.text.trim().isNotEmpty) {
                context.read<InventoryProvider>().addMerchant(
                  nameC.text.trim(),
                  phoneC.text.trim(),
                  customCode: codeC.text.trim(),
                  date: selectedDate.toString().split(' ')[0],
                  imageUrl: imageUrl,
                );
                Navigator.pop(context);
              } else {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("يرجى إدخال اسم التاجر")));
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green[800], foregroundColor: Colors.white),
            child: const Text("حفظ"),
          ),
        ],
      ),
      ),
    );
  }
}

// --- 2. شاشة تفاصيل التاجر (فاتورة احترافية) ---
class MerchantDetails extends StatefulWidget {
  final Merchant merchant;
  const MerchantDetails({super.key, required this.merchant});

  @override
  State<MerchantDetails> createState() => _MerchantDetailsState();
}

class _MerchantDetailsState extends State<MerchantDetails> {
  @override
  Widget build(BuildContext context) {
    final inventory = context.watch<InventoryProvider>();
    // Ensure we have the latest merchant data (e.g. for totalPaid updates)
    final currentMerchant = inventory.merchants.firstWhere(
      (m) => m.id == widget.merchant.id,
      orElse: () => widget.merchant,
    );
    final myGoods = inventory.getGoodsByMerchant(currentMerchant.id);

    // الحسابات الآلية (Automated Calculations)
    double grandTotal = _calculateGrandTotal(myGoods);
    double remaining = grandTotal - currentMerchant.totalPaid;

    return Scaffold(
      appBar: AppBar(
        title: const Text("فاتورة التاجر"),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.photo_camera),
            tooltip: "تغيير الصورة",
            onPressed: () => _changeMerchantImage(context, currentMerchant),
          ),
          IconButton(icon: const Icon(Icons.share), onPressed: () => _shareMerchantInvoice(currentMerchant, myGoods, grandTotal, remaining)),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ترويسة الفاتورة
            Center(
              child: Column(
                children: [
                  Text("T.A.L. KARGOO", style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.green[800])),
                  const Text("خدمات الشحن الدولي: اسطنبول - قسنطينة"),
                  const Divider(thickness: 2),
                ],
              ),
            ),
            const SizedBox(height: 10),
            // معلومات التاجر
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: currentMerchant.imageUrl != null && currentMerchant.imageUrl!.trim().isNotEmpty
                      ? () => _showImagePreviewDialog(context, currentMerchant.name, currentMerchant.imageUrl!)
                      : null,
                  child: _buildEntityAvatar(
                    title: currentMerchant.name,
                    imageUrl: currentMerchant.imageUrl,
                    bgColor: Colors.green[50]!,
                    fgColor: Colors.green[900]!,
                    radius: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("التاجر: ${currentMerchant.name}", style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text("الهاتف: ${currentMerchant.phone}"),
                  ],
                ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text("كود: ${currentMerchant.code}"),
                    Text("تاريخ التسليم: ${currentMerchant.dateAdded.split(' ')[0]}"),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),
            // جدول السلع
            const Text("تفاصيل الشحنات:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: _buildInvoiceTable(context, myGoods),
            ),
            const SizedBox(height: 20),
            // ملخص مالي في نهاية الفاتورة
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text("تفاصيل مالية:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                IconButton(
                  icon: const Icon(Icons.edit, color: Colors.green, size: 20),
                  onPressed: () => _showEditFinances(context, currentMerchant),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey[300]!),
              ),
              child: Column(
                children: [
                  _buildSummaryRow("إجمالي الوزن:", "${_calculateTotalWeight(myGoods)} kg"),
                  _buildSummaryRow("المجموع الكلي للفاتورة:", "$grandTotal DA", isBold: true, color: Colors.blue[800]),
                  _buildSummaryRow("إجمالي المدفوع:", "${currentMerchant.totalPaid} DA", color: Colors.green[700]),
                  _buildSummaryRow("إجمالي المتبقي:", "$remaining DA", color: Colors.red[700]),
                  const Divider(),
                  _buildSummaryRow("الحالة العامة:", myGoods.isEmpty ? "لا يوجد طرود" : "قيد المعالجة", isBold: true),
                ],
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: () => _showAddGood(context),
              icon: const Icon(Icons.add_box),
              label: const Text("إضافة بضاعة جديدة للفاتورة"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green[700],
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _changeMerchantImage(BuildContext context, Merchant merchant) async {
    try {
      final imageRef = await _pickAndSaveEntityImage(context, 'merchants');
      if (imageRef == null || !context.mounted) return;
      context.read<InventoryProvider>().updateMerchantImage(merchant.id, imageRef);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم تحديث صورة التاجر")));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("تعذر تحديث الصورة: $e")));
    }
  }

  Widget _buildInvoiceTable(BuildContext context, List<Good> goods) {
    return DataTable(
      columns: const [
        DataColumn(
          label: SizedBox(
            width: 86,
            child: Text("صورة السلع", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ),
        DataColumn(label: Text("السلعة", style: TextStyle(fontWeight: FontWeight.bold))),
        DataColumn(label: Text("الكمية", style: TextStyle(fontWeight: FontWeight.bold))),
        DataColumn(label: Text("السعر", style: TextStyle(fontWeight: FontWeight.bold))),
        DataColumn(label: Text("إجمالي", style: TextStyle(fontWeight: FontWeight.bold))),
        DataColumn(label: Text("الحالة", style: TextStyle(fontWeight: FontWeight.bold))),
        DataColumn(label: Text("إجراءات", style: TextStyle(fontWeight: FontWeight.bold))),
      ],
      rows: goods.map((g) => DataRow(
        cells: [
          DataCell(
            SizedBox(
              width: 86,
              child: Align(
                alignment: Alignment.centerRight,
                child: GestureDetector(
                  onTap: g.imageUrl != null && g.imageUrl!.trim().isNotEmpty
                      ? () => _showImagePreviewDialog(context, g.name, g.imageUrl!)
                      : null,
                  child: _buildEntityAvatar(
                    title: g.name,
                    imageUrl: g.imageUrl,
                    bgColor: Colors.green[50]!,
                    fgColor: Colors.green[900]!,
                    fallbackIcon: Icons.inventory_2,
                    radius: 16,
                    preferInitial: false,
                  ),
                ),
              ),
            ),
          ),
          DataCell(Text(g.name)),
          DataCell(Text(g.priceType == 'weight' ? "${g.weight}kg" : g.priceType == 'quantity' ? "${g.quantity}x" : "${g.count}عدد")),
          DataCell(Text("${g.unitPrice}")),
          DataCell(Text("${g.totalPrice}")),
          DataCell(Text(_getStatusText(g.status))),
          DataCell(Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.edit, color: Colors.blue),
                onPressed: () => _showEditGoodDialog(context, g),
                tooltip: "تعديل",
              ),
              IconButton(
                icon: const Icon(Icons.delete, color: Colors.red),
                onPressed: () => _showDeleteGoodConfirm(context, g),
                tooltip: "حذف",
              ),
            ],
          )),
        ],
      )).toList(),
    );
  }

  Widget _buildSummaryRow(String label, String value, {Color? color, bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontWeight: isBold ? FontWeight.bold : FontWeight.normal)),
          Text(value, style: TextStyle(fontWeight: FontWeight.bold, color: color)),
        ],
      ),
    );
  }

  double _calculateTotalWeight(List<Good> goods) {
    return goods.fold(0, (sum, item) => sum + item.weight);
  }

  double _calculateGrandTotal(List<Good> goods) {
    return goods.fold(0, (sum, item) => sum + item.totalPrice);
  }

  String _getStatusText(String status) {
    switch (status) {
      case 'istanbul': return "اسطنبول";
      case 'with_traveler': return "بالطريق";
      case 'algeria': return "قسنطينة";
      case 'delivered': return "تم الاستلام";
      case 'missing': return "ناقصة ⚠️";
      default: return status;
    }
  }

  void _shareMerchantInvoice(Merchant m, List<Good> goods, double total, double remaining) {
    String text = "📦 *T.A.L. KARGOO - فاتورة التاجر*\n\n"
        "👤 *التاجر:* ${m.name}\n"
        "🆔 *الكود:* ${m.code}\n"
        "📞 *الهاتف:* ${m.phone}\n"
        "📅 *تاريخ التسليم:* ${m.dateAdded.split(' ')[0]}\n"
        "---------------------------\n"
        "📋 *تفاصيل السلع:*\n";

    for (var g in goods) {
      String qtyDisplay = g.priceType == 'weight' ? '${g.weight}kg' : g.priceType == 'quantity' ? '${g.quantity}x' : '${g.count}عدد';
      text += "- ${g.name} | $qtyDisplay | سعر: ${g.unitPrice} | إجمالي: ${g.totalPrice}\n";
    }

    text += "---------------------------\n"
        "📊 *المجموع الكلي للسلع:* $total DA\n"
        "💰 *المدفوع:* ${m.totalPaid} DA\n"
        "⚠️ *المتبقي:* $remaining DA\n\n"
        "شكراً لتعاملكم مع T.A.L. KARGOO ✈️🇩🇿";

    SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: "فاتورة التاجر - ${m.name}",
      ),
    );
  }



  void _showEditFinances(BuildContext context, Merchant currentMerchant) {
    final paidC = TextEditingController(text: currentMerchant.totalPaid.toString());

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("تسجيل دفعة مالية"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: paidC, decoration: const InputDecoration(labelText: "المبلغ المدفوع"), keyboardType: TextInputType.number),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
          ElevatedButton(
            onPressed: () {
              context.read<InventoryProvider>().updateMerchantFinances(
                currentMerchant.id, 
                double.tryParse(paidC.text) ?? 0.0
              );
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green[800], foregroundColor: Colors.white),
            child: const Text("تحديث"),
          )
        ],
      ),
    );
  }

  void _showAddGood(BuildContext context) {
    final nameC = TextEditingController();
    final weightC = TextEditingController();
    final qtyC = TextEditingController(text: "1");
    final countC = TextEditingController(text: "0");
    final priceC = TextEditingController();
    String priceType = 'weight';
    File? selectedImage;
    String? imageUrl;
    bool isUploadingImage = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text("إضافة بضاعة"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ElevatedButton.icon(
                  onPressed: () async {
                    if (isUploadingImage) return;
                    final picker = ImagePicker();
                    final source = await showDialog<ImageSource>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text("اختيار مصدر الصورة"),
                        content: const Text("اختر من المعرض أو الكاميرا"),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, ImageSource.gallery),
                            child: const Text("المعرض"),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, ImageSource.camera),
                            child: const Text("الكاميرا"),
                          ),
                        ],
                      ),
                    );

                    if (source != null) {
                      final pickedFile = await picker.pickImage(source: source);
                      if (pickedFile != null) {
                        setState(() {
                          selectedImage = File(pickedFile.path);
                          isUploadingImage = true;
                        });
                        
                        // Auto upload
                        try {
                          final saved = await _saveImageForSync(pickedFile.path, 'goods');
                          setState(() {
                            selectedImage = File(saved.localPath);
                            imageUrl = saved.imageRef;
                            isUploadingImage = false;
                          });
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم رفع الصورة بنجاح")));
                          }
                        } catch (e) {
                          setState(() => isUploadingImage = false);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("خطأ في رفع الصورة: $e")));
                          }
                        }
                      }
                    }
                  },
                  icon: const Icon(Icons.image),
                  label: const Text("إضافة صورة"),
                ),
                if (isUploadingImage)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text("جاري رفع الصورة..."),
                  ),
                if (selectedImage != null)
                  Column(
                    children: [
                      const SizedBox(height: 10),
                      Image.file(selectedImage!, height: 100, width: 100, fit: BoxFit.cover),
                      const SizedBox(height: 10),
                    ],
                  ),
                const SizedBox(height: 10),
                TextField(controller: nameC, decoration: const InputDecoration(labelText: "اسم السلعة")),
                TextField(controller: qtyC, decoration: const InputDecoration(labelText: "الكمية"), keyboardType: TextInputType.number),
                TextField(controller: countC, decoration: const InputDecoration(labelText: "العدد"), keyboardType: TextInputType.number),
                TextField(controller: weightC, decoration: const InputDecoration(labelText: "الوزن الكلي (kg)"), keyboardType: TextInputType.number),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: priceType,
                  decoration: const InputDecoration(labelText: "طريقة حساب السعر"),
                  items: const [
                    DropdownMenuItem(value: 'weight', child: Text("حسب الوزن")),
                    DropdownMenuItem(value: 'quantity', child: Text("حسب الكمية")),
                    DropdownMenuItem(value: 'count', child: Text("حسب العدد")),
                  ],
                  onChanged: (v) => setState(() => priceType = v!),
                ),
                TextField(controller: priceC, decoration: const InputDecoration(labelText: "سعر الوحدة"), keyboardType: TextInputType.number),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
            ElevatedButton(
              onPressed: () {
                if (isUploadingImage) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("انتظر حتى يكتمل رفع الصورة")));
                  return;
                }
                if (nameC.text.isNotEmpty) {
                  context.read<InventoryProvider>().addGood(
                    nameC.text,
                    int.tryParse(qtyC.text) ?? 1,
                    double.tryParse(weightC.text) ?? 0.0,
                    widget.merchant.id,
                    count: int.tryParse(countC.text) ?? 0,
                    unitPrice: double.tryParse(priceC.text) ?? 0.0,
                    priceType: priceType,
                    unit: 'kg',
                    imageUrl: imageUrl,
                  );
                  Navigator.pop(ctx);
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.green[800], foregroundColor: Colors.white),
              child: const Text("إضافة للفاتورة"),
            )
          ],
        ),
      ),
    );
  }

  void _showEditGoodDialog(BuildContext context, Good good) {
    final nameC = TextEditingController(text: good.name);
    final weightC = TextEditingController(text: good.weight.toString());
    final qtyC = TextEditingController(text: good.quantity.toString());
    final countC = TextEditingController(text: good.count.toString());
    final priceC = TextEditingController(text: good.unitPrice.toString());
    String priceType = good.priceType;
    String? imageUrl = good.imageUrl;
    bool isUploadingImage = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text("تعديل السلعة"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ElevatedButton.icon(
                  onPressed: () async {
                    if (isUploadingImage) return;
                    final picker = ImagePicker();
                    final source = await showDialog<ImageSource>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text("اختيار مصدر الصورة"),
                        content: const Text("اختر من المعرض أو الكاميرا"),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, ImageSource.gallery),
                            child: const Text("المعرض"),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, ImageSource.camera),
                            child: const Text("الكاميرا"),
                          ),
                        ],
                      ),
                    );

                    if (source != null) {
                      final pickedFile = await picker.pickImage(source: source);
                      if (pickedFile != null) {
                        setState(() => isUploadingImage = true);
                        // Auto upload
                        try {
                          final saved = await _saveImageForSync(pickedFile.path, 'goods');
                          setState(() {
                            imageUrl = saved.imageRef;
                            isUploadingImage = false;
                          });
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم رفع الصورة بنجاح")));
                          }
                        } catch (e) {
                          setState(() => isUploadingImage = false);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("خطأ في رفع الصورة: $e")));
                          }
                        }
                      }
                    }
                  },
                  icon: const Icon(Icons.image),
                  label: const Text("تغيير الصورة"),
                ),
                if (isUploadingImage)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text("جاري رفع الصورة..."),
                  ),
                if (imageUrl != null)
                  Column(
                    children: [
                      const SizedBox(height: 10),
                      Image(
                        image: _imageProviderFromPath(imageUrl!),
                        height: 100,
                        width: 100,
                        fit: BoxFit.cover,
                      ),
                      const SizedBox(height: 10),
                    ],
                  ),
                TextField(controller: nameC, decoration: const InputDecoration(labelText: "اسم السلعة")),
                TextField(controller: qtyC, decoration: const InputDecoration(labelText: "الكمية"), keyboardType: TextInputType.number),
                TextField(controller: countC, decoration: const InputDecoration(labelText: "العدد"), keyboardType: TextInputType.number),
                TextField(controller: weightC, decoration: const InputDecoration(labelText: "الوزن الكلي (kg)"), keyboardType: TextInputType.number),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: priceType,
                  decoration: const InputDecoration(labelText: "طريقة حساب السعر"),
                  items: const [
                    DropdownMenuItem(value: 'weight', child: Text("حسب الوزن")),
                    DropdownMenuItem(value: 'quantity', child: Text("حسب الكمية")),
                    DropdownMenuItem(value: 'count', child: Text("حسب العدد")),
                  ],
                  onChanged: (v) => setState(() => priceType = v!),
                ),
                TextField(controller: priceC, decoration: const InputDecoration(labelText: "سعر الوحدة"), keyboardType: TextInputType.number),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
          ElevatedButton(
            onPressed: () {
              if (isUploadingImage) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("انتظر حتى يكتمل رفع الصورة")));
                return;
              }
              if (nameC.text.isNotEmpty) {
                  context.read<InventoryProvider>().updateGood(
                    good.id,
                    name: nameC.text,
                    quantity: int.tryParse(qtyC.text),
                    weight: double.tryParse(weightC.text),
                    count: int.tryParse(countC.text),
                    unitPrice: double.tryParse(priceC.text),
                    priceType: priceType,
                    imageUrl: imageUrl,
                  );
                  Navigator.pop(ctx);
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blue[800], foregroundColor: Colors.white),
              child: const Text("تحديث"),
            )
          ],
        ),
      ),
    );
  }

  void _showDeleteGoodConfirm(BuildContext context, Good good) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("حذف السلعة"),
        content: Text("هل أنت متأكد من حذف '${good.name}' من الفاتورة؟\nسيتم حذفها نهائياً."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
          ElevatedButton(
            onPressed: () {
              context.read<InventoryProvider>().deleteGood(good.id);
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: const Text("حذف"),
          ),
        ],
      ),
    );
  }

}

// --- 3. شاشة المخازن (اسطنبول / الجزائر) ---
class WarehousePage extends StatelessWidget {
  final bool isIstanbul;
  const WarehousePage({super.key, required this.isIstanbul});

  @override
  Widget build(BuildContext context) {
    final inv = context.watch<InventoryProvider>();
    final list = isIstanbul ? inv.istanbulWarehouse : inv.algeriaWarehouse;

    return Scaffold(
      appBar: AppBar(
        title: Text(isIstanbul ? "مخزن اسطنبول 🇹🇷" : "مخزن قسنطينة 🇩🇿"),
        backgroundColor: isIstanbul ? Colors.red[700] : Colors.green[800],
        foregroundColor: Colors.white,
        actions: !isIstanbul ? [
          IconButton(
            icon: const Icon(Icons.receipt),
            tooltip: "فاتورة الاستلام",
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReceivedInvoiceScreen())),
          ),
        ] : null,
      ),
      body: !isIstanbul 
        ? DefaultTabController(
            length: 2,
            child: Scaffold(
              appBar: PreferredSize(
                preferredSize: const Size.fromHeight(50),
                child: Container(
                  color: Colors.green[50],
                  child: TabBar(
                    labelColor: Colors.green[900],
                    unselectedLabelColor: Colors.grey,
                    indicatorColor: Colors.green[900],
                    tabs: const [
                      Tab(icon: Icon(Icons.warehouse), text: "في المخزن"),
                      Tab(icon: Icon(Icons.local_shipping), text: "قيد الوصول"),
                    ],
                  ),
                ),
              ),
              body: TabBarView(
                children: [
                  _buildGoodsList(context, list, false),
                  _buildTransitList(context, inv),
                ],
              ),
            ),
          )
        : _buildGoodsList(context, list, true),
    );
  }

  Widget _buildGoodsList(BuildContext context, List<Good> list, bool isIstanbul) {
    final inv = context.read<InventoryProvider>();
    return list.isEmpty
        ? Center(child: Text("المخزن فارغ حالياً", style: TextStyle(color: Colors.grey[600])))
        : ListView.builder(
            itemCount: list.length,
            itemBuilder: (ctx, i) {
              final good = list[i];
              final merchant = inv.merchants.firstWhere(
                (m) => m.id == good.merchantId,
                orElse: () => Merchant(id: '', name: 'غير معروف', phone: '', code: '', dateAdded: ''),
              );
              final priceTypeText = good.priceType == 'weight' ? 'وزن' : (good.priceType == 'quantity' ? 'كمية' : 'عدد');
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: ListTile(
                  leading: _buildEntityAvatar(
                    title: good.name,
                    imageUrl: good.imageUrl,
                    bgColor: (isIstanbul ? Colors.red[50] : Colors.green[50])!,
                    fgColor: (isIstanbul ? Colors.red[700] : Colors.green[800])!,
                    fallbackIcon: Icons.inventory_2,
                    radius: 24,
                    preferInitial: false,
                  ),
                  title: Text(good.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("الوزن: ${good.weight} kg | الكمية: ${good.quantity}"),
                      Text("السعر: ${good.unitPrice} DA | النوع: $priceTypeText"),
                      Text("التاريخ: ${good.dateAdded.split(' ')[0]} | التاجر: ${merchant.name}"),
                    ],
                  ),
                  onTap: !isIstanbul ? () => inv.receiveInAlgeria(good.id) : null,
                  trailing: isIstanbul
                    ? IconButton(icon: const Icon(Icons.flight_takeoff, color: Colors.red), onPressed: () => _assignToTravelerDialog(ctx, good))
                    : IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => utils.showDeleteConfirm(ctx, "السلعة", good.name, () => inv.deleteGood(good.id))),
                ),
              );
            },
          );
  }

  Widget _buildTransitList(BuildContext context, InventoryProvider inv) {
    final transitGoods = inv.getTransitGoods();
    return transitGoods.isEmpty
        ? const Center(child: Text("لا توجد شحنات قيد الوصول حالياً"))
        : ListView.builder(
            itemCount: transitGoods.length,
            itemBuilder: (ctx, i) {
              final good = transitGoods[i];
              return Card(
                color: Colors.red[50],
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: ListTile(
                  leading: _buildEntityAvatar(
                    title: good.name,
                    imageUrl: good.imageUrl,
                    bgColor: Colors.red[50]!,
                    fgColor: Colors.red[700]!,
                    fallbackIcon: Icons.local_shipping,
                    radius: 24,
                    preferInitial: false,
                  ),
                  title: Text(good.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("الوزن: ${good.weight} kg"),
                      Text("الكمية: ${good.quantity}"),
                    ],
                  ),
                  trailing: ElevatedButton(
                    onPressed: () => _showReceiveDialog(ctx, good),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
                    child: const Text("استلام"),
                  ),
                ),
              );
            },
          );
  }

  void _showReceiveDialog(BuildContext context, Good good) {
    final qtyC = TextEditingController(text: good.quantity.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("تأكيد وصول السلعة"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("السلعة: ${good.name}"),
              Text("الكمية المرسلة: ${good.quantity}"),
              const SizedBox(height: 15),
              const Text("أدخل الكمية التي وصلت فعلياً (إذا كان هناك نقص):", style: TextStyle(fontSize: 12, color: Colors.grey)),
              TextField(
                controller: qtyC,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                keyboardType: TextInputType.number,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
          ElevatedButton(
            onPressed: () {
              int? q = int.tryParse(qtyC.text);
              if (q != null && q >= 0 && q <= good.quantity) {
                context.read<InventoryProvider>().receiveFromTraveler(good.id, receivedQuantity: q);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم تحديث حالة السلعة بنجاح")));
              } else {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("يرجى إدخال كمية صحيحة")));
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
            child: const Text("تأكيد الاستلام"),
          )
        ],
      ),
    );
  }

  void _assignToTravelerDialog(BuildContext context, Good good) {
    final inv = context.read<InventoryProvider>();
    final quantityController = TextEditingController(text: good.quantity.toString());
    final weightController = TextEditingController(text: good.weight.toString());
    String? selectedTravelerId;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text("إدارة وإسناد السلعة", style: TextStyle(fontWeight: FontWeight.bold)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("الاسم: ${good.name}", style: const TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text("الوزن الحالي: ${good.weight} kg"),
                      Text("الكمية الحالية: ${good.quantity}"),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: selectedTravelerId,
                  decoration: const InputDecoration(labelText: "إسناد لمسافر (اختياري)", border: OutlineInputBorder()),
                  items: inv.travelers.map((t) => DropdownMenuItem(value: t.id, child: Text(t.name))).toList(),
                  onChanged: (v) => setState(() => selectedTravelerId = v),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: quantityController,
                  decoration: const InputDecoration(
                    labelText: "الكمية",
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.numbers),
                  ),
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: weightController,
                  decoration: const InputDecoration(
                    labelText: "الوزن (kg)",
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.scale),
                  ),
                  keyboardType: TextInputType.number,
                ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                final data = "الاسم: ${good.name}\nالوزن: ${good.weight} kg\nالكمية: ${good.quantity}";
                await Clipboard.setData(ClipboardData(text: data));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم نسخ البيانات إلى الحافظة")));
              },
              icon: const Icon(Icons.copy, color: Colors.blue),
              label: const Text("نسخ", style: TextStyle(color: Colors.blue)),
            ),
            TextButton.icon(
              onPressed: () => _showDeleteGoodConfirmWarehouse(context, good, () {
                Navigator.pop(ctx);
              }),
              icon: const Icon(Icons.delete, color: Colors.red),
              label: const Text("مسح", style: TextStyle(color: Colors.red)),
            ),
            ElevatedButton.icon(
              onPressed: () {
                final qty = int.tryParse(quantityController.text);
                final wgt = double.tryParse(weightController.text);

                if (qty == null || qty <= 0 || qty > good.quantity) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("يرجى إدخال كمية صحيحة")));
                  return;
                }
                if (wgt == null || wgt <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("يرجى إدخال وزن صحيح")));
                  return;
                }

                if (selectedTravelerId != null) {
                  inv.assignToTraveler(good.id, selectedTravelerId!, splitQuantity: qty);
                } else {
                  inv.updateGood(good.id, quantity: qty, weight: wgt);
                }
                
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم تنفيذ العملية بنجاح")));
              },
              icon: const Icon(Icons.save),
              label: const Text("تنفيذ"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showDeleteGoodConfirmWarehouse(BuildContext context, Good good, VoidCallback onDelete) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("حذف السلعة"),
        content: Text("هل أنت متأكد من حذف '${good.name}' من المخزن؟\nسيتم حذفها نهائياً."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
          ElevatedButton(
            onPressed: () {
              context.read<InventoryProvider>().deleteGood(good.id);
              onDelete();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: const Text("حذف"),
          ),
        ],
      ),
    );
  }
}

// --- 4. شاشة المسافرين (قائمة المسافرين) ---
class TravelersPage extends StatelessWidget {
  const TravelersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final inv = context.watch<InventoryProvider>();
    return Scaffold(
      appBar: AppBar(
        title: const Text("T.A.L. KARGOO - المسافرين"), 
        backgroundColor: Colors.red[700], 
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_sweep),
            tooltip: "سلة المحذوفات",
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TravelerTrashScreen())),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _addTravelerDialog(context),
        backgroundColor: Colors.red[700],
        child: const Icon(Icons.person_add, color: Colors.white),
      ),
      body: inv.travelers.isEmpty
          ? const Center(child: Text("لا يوجد مسافرين حالياً"))
          : ListView.builder(
              itemCount: inv.travelers.length,
              itemBuilder: (ctx, i) {
                final t = inv.travelers[i];
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  elevation: 3,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(12),
                    leading: GestureDetector(
                      onTap: t.imageUrl != null && t.imageUrl!.trim().isNotEmpty
                          ? () => _showImagePreviewDialog(context, t.name, t.imageUrl!)
                          : null,
                      child: _buildEntityAvatar(
                        title: t.name,
                        imageUrl: t.imageUrl,
                        bgColor: Colors.red[50]!,
                        fgColor: Colors.red[900]!,
                        fallbackIcon: Icons.flight_takeoff,
                      ),
                    ),
                    title: Text(t.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text("الكود: ${t.code}\nالهاتف: ${t.phone}"),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () => utils.showDeleteConfirm(context, "المسافر", t.name, () {
                            context.read<InventoryProvider>().deleteTraveler(t.id);
                          }),
                        ),
                        const Icon(Icons.arrow_forward_ios, color: Colors.red, size: 16),
                      ],
                    ),
                    onTap: () => Navigator.push(ctx, MaterialPageRoute(builder: (_) => TravelerDetails(traveler: t))),
                  ),
                );
              },
            ),
    );
  }

  void _addTravelerDialog(BuildContext context) {
    final nameC = TextEditingController();
    final phoneC = TextEditingController();
    final codeC = TextEditingController();
    DateTime selectedDate = DateTime.now();
    File? selectedImage;
    String? imageUrl;
    bool isUploadingImage = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
        title: const Text("إضافة مسافر جديد"),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameC, decoration: const InputDecoration(labelText: "اسم المسافر", border: OutlineInputBorder())),
              const SizedBox(height: 15),
              TextField(controller: phoneC, decoration: const InputDecoration(labelText: "رقم الهاتف", border: OutlineInputBorder()), keyboardType: TextInputType.phone),
              const SizedBox(height: 15),
              TextField(controller: codeC, decoration: const InputDecoration(labelText: "كود المسافر (اختياري)", border: OutlineInputBorder(), hintText: "سيتم توليده آلياً إذا ترك فارغاً")),
              const SizedBox(height: 15),
              ListTile(
                title: Text("التاريخ: ${selectedDate.toString().split(' ')[0]}"),
                trailing: const Icon(Icons.calendar_today),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Colors.grey)),
                onTap: () async {
                  final d = await showDatePicker(context: context, initialDate: selectedDate, firstDate: DateTime(2020), lastDate: DateTime(2030));
                  if (d != null) {
                    setState(() => selectedDate = d);
                  }
                },
              ),
              const SizedBox(height: 15),
              ElevatedButton.icon(
                onPressed: () async {
                  if (isUploadingImage) return;
                  final picker = ImagePicker();
                  final source = await showDialog<ImageSource>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text("اختيار مصدر الصورة"),
                      content: const Text("اختر من المعرض أو الكاميرا"),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, ImageSource.gallery),
                          child: const Text("المعرض"),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, ImageSource.camera),
                          child: const Text("الكاميرا"),
                        ),
                      ],
                    ),
                  );

                  if (source != null) {
                    final pickedFile = await picker.pickImage(source: source);
                    if (pickedFile != null) {
                      setState(() {
                        selectedImage = File(pickedFile.path);
                        isUploadingImage = true;
                      });
                      
                      // Auto upload
                      try {
                        final saved = await _saveImageForSync(pickedFile.path, 'travelers');
                        setState(() {
                          selectedImage = File(saved.localPath);
                          imageUrl = saved.imageRef;
                          isUploadingImage = false;
                        });
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم رفع الصورة بنجاح")));
                        }
                      } catch (e) {
                        setState(() => isUploadingImage = false);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("خطأ في رفع الصورة: $e")));
                        }
                      }
                    }
                  }
                },
                icon: const Icon(Icons.image),
                label: const Text("إضافة صورة"),
              ),
              if (selectedImage != null)
                Column(
                  children: [
                    const SizedBox(height: 10),
                    Image.file(selectedImage!, height: 100, width: 100, fit: BoxFit.cover),
                    const SizedBox(height: 10),
                  ],
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
          ElevatedButton(
            onPressed: () {
              if (isUploadingImage) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("انتظر حتى يكتمل رفع الصورة")));
                return;
              }
              if (nameC.text.trim().isNotEmpty) {
                context.read<InventoryProvider>().addTraveler(
                  nameC.text.trim(),
                  phoneC.text.trim(),
                  customCode: codeC.text.trim(),
                  date: selectedDate.toString().split(' ')[0],
                  imageUrl: imageUrl,
                );
                Navigator.pop(ctx);
              } else {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("يرجى إدخال اسم المسافر")));
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red[700], foregroundColor: Colors.white),
            child: const Text("حفظ"),
          ),
        ],
      ),
      ),
    );
  }
}

// --- 5. شاشة تفاصيل المسافر (فاتورة الرحلة) ---
class TravelerDetails extends StatelessWidget {
  final Traveler traveler;
  const TravelerDetails({super.key, required this.traveler});

  @override
  Widget build(BuildContext context) {
    final inventory = context.watch<InventoryProvider>();
    final currentTraveler = inventory.travelers.firstWhere(
      (t) => t.id == traveler.id,
      orElse: () => traveler,
    );
    final myGoods = inventory.getGoodsByTraveler(currentTraveler.id);

    return Scaffold(
      appBar: AppBar(
        title: const Text("فاتورة الرحلة"),
        backgroundColor: Colors.red[700],
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.photo_camera),
            tooltip: "تغيير الصورة",
            onPressed: () => _changeTravelerImage(context, currentTraveler),
          ),
          IconButton(icon: const Icon(Icons.share), onPressed: () => _shareTravelerInvoice(currentTraveler, myGoods)),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          double titleFontSize = constraints.maxWidth > 600 ? 24 : 18;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ترويسة الفاتورة
                Center(
                  child: Column(
                    children: [
                      Text("T.A.L. KARGOO", style: TextStyle(fontSize: titleFontSize, fontWeight: FontWeight.bold, color: Colors.red[700])),
                      const Text("تنسيق الشحنات مع المسافرين"),
                      const Divider(thickness: 2),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // معلومات المسافر
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("المسافر: ${currentTraveler.name}", style: const TextStyle(fontWeight: FontWeight.bold), softWrap: true),
                          Text("الهاتف: ${currentTraveler.phone}", softWrap: true),
                          Text("الكود: ${currentTraveler.code}", softWrap: true),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: currentTraveler.imageUrl != null && currentTraveler.imageUrl!.trim().isNotEmpty
                          ? () => _showImagePreviewDialog(context, currentTraveler.name, currentTraveler.imageUrl!)
                          : null,
                      child: _buildEntityAvatar(
                        title: currentTraveler.name,
                        imageUrl: currentTraveler.imageUrl,
                        bgColor: Colors.red[50]!,
                        fgColor: Colors.red[700]!,
                        fallbackIcon: Icons.airplane_ticket,
                        radius: 24,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                // جدول السلع
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Flexible(child: Text("السلع المحمولة في هذه الرحلة:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16), softWrap: true)),
                    ElevatedButton.icon(
                      onPressed: () => _showAddGoodsToTraveler(context, inventory),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text("إضافة سلع"),
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.red[700], foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 10)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _buildGoodsTable(context, myGoods),
                const SizedBox(height: 20),
                // تفاصيل الحساب
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Flexible(child: Text("تفاصيل الحساب المالي:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16), softWrap: true)),
                    IconButton(
                      icon: const Icon(Icons.edit, color: Colors.green, size: 20),
                      onPressed: () => _showEditFinances(context, currentTraveler),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red[50],
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red[200]!),
                  ),
                  child: Column(
                    children: [
                      _buildSummaryRow("إجمالي الوزن المحمول:", "${_calculateTotalWeight(myGoods)} kg"),
                      _buildSummaryRow("مجموع قيمة السلع:", "${_calculateGrandTotal(myGoods)} DA", isBold: true, color: Colors.blue[800]),
                      _buildSummaryRow("سعر الرحلة المتفق عليه:", "${currentTraveler.totalTripPrice} DA"),
                      _buildSummaryRow("المبلغ المدفوع للمسافر:", "${currentTraveler.amountPaid} DA", color: Colors.green[700]),
                      _buildSummaryRow("المبلغ المتبقي له:", "${currentTraveler.remainingBalance} DA", color: Colors.red[700]),
                      const Divider(),
                      _buildSummaryRow("عدد الطرود المحمولة:", "${myGoods.length}", isBold: true),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _changeTravelerImage(BuildContext context, Traveler traveler) async {
    try {
      final imageRef = await _pickAndSaveEntityImage(context, 'travelers');
      if (imageRef == null || !context.mounted) return;
      context.read<InventoryProvider>().updateTravelerImage(traveler.id, imageRef);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم تحديث صورة المسافر")));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("تعذر تحديث الصورة: $e")));
    }
  }

  Widget _buildGoodsTable(BuildContext context, List<Good> goods) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: const [
          DataColumn(
            label: SizedBox(
              width: 86,
              child: Text("صورة السلع", style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
          DataColumn(label: Text("السلعة", style: TextStyle(fontWeight: FontWeight.bold))),
          DataColumn(label: Text("الكمية", style: TextStyle(fontWeight: FontWeight.bold))),
          DataColumn(label: Text("السعر", style: TextStyle(fontWeight: FontWeight.bold))),
          DataColumn(label: Text("إجمالي", style: TextStyle(fontWeight: FontWeight.bold))),
          DataColumn(label: Text("ملاحظات", style: TextStyle(fontWeight: FontWeight.bold))),
          DataColumn(label: Text("وصل؟", style: TextStyle(fontWeight: FontWeight.bold))),
        ],
        rows: goods.map((g) {
          bool isMissing = g.status == 'missing';
          return DataRow(
            color: isMissing ? WidgetStateProperty.all(Colors.orange[50]) : null,
            cells: [
              DataCell(
                SizedBox(
                  width: 86,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: GestureDetector(
                      onTap: g.imageUrl != null && g.imageUrl!.trim().isNotEmpty
                          ? () => _showImagePreviewDialog(context, g.name, g.imageUrl!)
                          : null,
                      child: _buildEntityAvatar(
                        title: g.name,
                        imageUrl: g.imageUrl,
                        bgColor: Colors.red[50]!,
                        fgColor: Colors.red[700]!,
                        fallbackIcon: Icons.inventory_2,
                        radius: 16,
                        preferInitial: false,
                      ),
                    ),
                  ),
                ),
              ),
              DataCell(Text(g.name, style: TextStyle(color: isMissing ? Colors.red : null))),
              DataCell(Text(g.priceType == 'weight' ? "${g.weight}kg" : g.priceType == 'quantity' ? "${g.quantity}x" : "${g.count}عدد")),
              DataCell(
                InkWell(
                  onTap: () => _showEditPriceDialog(context, g),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text("${g.unitPrice}"),
                      const SizedBox(width: 4),
                      const Icon(Icons.edit, size: 16, color: Colors.blue),
                    ],
                  ),
                ),
              ),
              DataCell(Text("${g.totalPrice}")),
              DataCell(
                InkWell(
                  onTap: () => _showNoteDialog(context, g),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    child: Text(g.note ?? "إضافة...", style: TextStyle(color: g.note != null ? Colors.red : Colors.grey, fontSize: 10)),
                  ),
                ),
              ),
              DataCell(
                Center(
                  child: g.status == 'with_traveler'
                    ? IconButton(
                        icon: const Icon(Icons.check_circle_outline, color: Colors.green, size: 20),
                        onPressed: () => _showReceiveDialog(context, g),
                      )
                    : Icon(
                        isMissing ? Icons.warning_amber_rounded : Icons.check_circle,
                        color: isMissing ? Colors.red : Colors.green,
                        size: 20
                      ),
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }

  void _showNoteDialog(BuildContext context, Good good) {
    final noteC = TextEditingController(text: good.note);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("ملاحظات الجودة"),
        content: TextField(controller: noteC, decoration: const InputDecoration(labelText: "سجل أي نقص أو تلف", border: OutlineInputBorder()), maxLines: 3),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
          ElevatedButton(
            onPressed: () {
              context.read<InventoryProvider>().updateGoodNote(good.id, noteC.text);
              Navigator.pop(ctx);
            },
            child: const Text("حفظ"),
          )
        ],
      ),
    );
  }

  void _showEditPriceDialog(BuildContext context, Good good) {
    final priceC = TextEditingController(text: good.unitPrice.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("تعديل سعر الوحدة"),
        content: TextField(
          controller: priceC,
          decoration: const InputDecoration(labelText: "سعر الوحدة الجديد", border: OutlineInputBorder()),
          keyboardType: TextInputType.number,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
          ElevatedButton(
            onPressed: () {
              double? newPrice = double.tryParse(priceC.text);
              if (newPrice != null && newPrice >= 0) {
                context.read<InventoryProvider>().updateGood(good.id, unitPrice: newPrice);
                Navigator.pop(ctx);
              } else {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("يرجى إدخال سعر صحيح")));
              }
            },
            child: const Text("تحديث"),
          )
        ],
      ),
    );
  }

  void _showReceiveDialog(BuildContext context, Good good) {
    final qtyC = TextEditingController(text: good.quantity.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("تأكيد وصول السلعة"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("السلعة: ${good.name}"),
              Text("الكمية المرسلة: ${good.quantity}"),
              const SizedBox(height: 15),
              const Text("أدخل الكمية التي وصلت فعلياً (إذا كان هناك نقص):", style: TextStyle(fontSize: 12, color: Colors.grey)),
              TextField(
                controller: qtyC,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                keyboardType: TextInputType.number,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
          ElevatedButton(
            onPressed: () {
              int? q = int.tryParse(qtyC.text);
              if (q != null && q >= 0 && q <= good.quantity) {
                context.read<InventoryProvider>().receiveFromTraveler(good.id, receivedQuantity: q);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم تحديث حالة السلعة بنجاح")));
              } else {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("يرجى إدخال كمية صحيحة")));
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
            child: const Text("تأكيد الاستلام"),
          )
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {Color? color, bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontWeight: isBold ? FontWeight.bold : FontWeight.normal)),
          Text(value, style: TextStyle(fontWeight: FontWeight.bold, color: color)),
        ],
      ),
    );
  }

  double _calculateTotalWeight(List<Good> goods) {
    return goods.fold(0, (sum, item) => sum + item.weight);
  }

  double _calculateGrandTotal(List<Good> goods) {
    return goods.fold(0, (sum, item) => sum + item.totalPrice);
  }

  void _showEditFinances(BuildContext context, Traveler currentTraveler) {
    final priceC = TextEditingController(text: currentTraveler.totalTripPrice.toString());
    final paidC = TextEditingController(text: currentTraveler.amountPaid.toString());

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("تعديل حساب الرحلة"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: priceC, decoration: const InputDecoration(labelText: "السعر الكلي للرحلة"), keyboardType: TextInputType.number),
              const SizedBox(height: 10),
              TextField(controller: paidC, decoration: const InputDecoration(labelText: "المبلغ المدفوع"), keyboardType: TextInputType.number),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
          ElevatedButton(
            onPressed: () {
              context.read<InventoryProvider>().updateTravelerFinances(
                currentTraveler.id, 
                double.tryParse(priceC.text) ?? 0.0, 
                double.tryParse(paidC.text) ?? 0.0
              );
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red[700], foregroundColor: Colors.white),
            child: const Text("تحديث"),
          )
        ],
      ),
    );
  }

  void _shareTravelerInvoice(Traveler t, List<Good> goods) {
    String text = "✈️ *T.A.L. KARGOO - فاتورة الرحلة*\n\n"
        "👤 *المسافر:* ${t.name}\n"
        "📞 *الهاتف:* ${t.phone}\n"
        "---------------------------\n"
        "📋 *السلع المحمولة:*\n";

    for (var g in goods) {
      String note = g.note != null ? " (⚠️ ${g.note})" : "";
      text += "- ${g.name}$note | ${g.priceType == 'weight' ? '${g.weight}kg' : g.priceType == 'quantity' ? '${g.quantity}x' : '${g.count}عدد'} | إجمالي: ${g.totalPrice}\n";
    }

    text += "---------------------------\n"
        "📊 *مجموع قيمة السلع:* ${_calculateGrandTotal(goods)} DA\n"
        "💳 *إجمالي سعر الرحلة:* ${t.totalTripPrice} DA\n"
        "✅ *المدفوع:* ${t.amountPaid} DA\n"
        "🔔 *المتبقي له:* ${t.remainingBalance} DA\n\n"
        "T.A.L. KARGOO - شحن آمن وسريع 🇩🇿";

    SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: "فاتورة الرحلة - ${t.name}",
      ),
    );
  }



  void _showAddGoodsToTraveler(BuildContext context, InventoryProvider inv) {
    final istanbulGoods = inv.istanbulWarehouse;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("إضافة سلع للرحلة"),
        content: istanbulGoods.isEmpty 
          ? const Text("لا توجد سلع متوفرة في مخزن اسطنبول حالياً.")
          : SizedBox(
              width: double.maxFinite,
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: istanbulGoods.length,
                itemBuilder: (c, i) {
                  final good = istanbulGoods[i];
                  return ListTile(
                    title: Text(good.name),
                    subtitle: Text("الكمية المتاحة: ${good.quantity}"),
                    trailing: const Icon(Icons.add_circle, color: Colors.green),
                    onTap: () {
                      Navigator.pop(ctx);
                      _showSplitQuantityDialog(context, inv, good);
                    },
                  );
                },
              ),
            ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إغلاق")),
        ],
      ),
    );
  }

  void _showSplitQuantityDialog(BuildContext context, InventoryProvider inv, Good good) {
    final qtyC = TextEditingController(text: good.quantity.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("تقسيم السلعة: ${good.name}"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text("الكمية الكلية المتوفرة: ${good.quantity}"),
              const SizedBox(height: 15),
              TextField(
                controller: qtyC,
                decoration: const InputDecoration(labelText: "الكمية المراد إرسالها مع المسافر", border: OutlineInputBorder()),
                keyboardType: TextInputType.number,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
          ElevatedButton(
            onPressed: () {
              int? q = int.tryParse(qtyC.text);
              if (q != null && q > 0 && q <= good.quantity) {
                inv.assignToTraveler(good.id, traveler.id, splitQuantity: q);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("تم إسناد $q قطع للمسافر بنجاح")));
              } else {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("يرجى إدخال كمية صحيحة")));
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
            child: const Text("تأكيد النقل"),
          )
        ],
      ),
    );
  }
}

// --- 6. شاشة الإعدادات (تغيير كلمة المرور والاسم) ---
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _userC;
  late TextEditingController _passC;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _userC = TextEditingController(text: auth.currentUser?.username);
    _passC = TextEditingController();
  }

  @override
  void dispose() {
    _userC.dispose();
    _passC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final inventory = context.watch<InventoryProvider>();
    final pendingSync = inventory.pendingSyncChanges;
    final pendingLabel = pendingSync > 99 ? '99+' : pendingSync.toString();
    if (auth.currentUser?.username != null && _userC.text != auth.currentUser!.username) {
      _userC.text = auth.currentUser!.username;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text("الإعدادات"),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: "حالة المزامنة",
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SyncStatusScreen()),
            ),
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.sync),
                if (pendingSync > 0)
                  Positioned(
                    right: -7,
                    top: -6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.red[700],
                        borderRadius: BorderRadius.circular(10),
                      ),
                      constraints: const BoxConstraints(minWidth: 18, minHeight: 14),
                      child: Text(
                        pendingLabel,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            const CircleAvatar(radius: 50, child: Icon(Icons.person, size: 50)),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChangeCredentialsScreen())),
              icon: const Icon(Icons.edit),
              label: const Text("تغيير اسم المستخدم وكلمة المرور"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue[700],
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncStatusScreen())),
              icon: const Icon(Icons.sync),
              label: const Text("حالة المزامنة"),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
            const SizedBox(height: 20),
            TextField(controller: _userC, textAlign: TextAlign.right, decoration: const InputDecoration(labelText: "اسم المستخدم الحالي", border: OutlineInputBorder()), readOnly: true),
            const SizedBox(height: 20),
            const Text("لتحديث البيانات، استخدم الزر أعلاه.", textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
            const Spacer(),
            TextButton.icon(
              onPressed: () => auth.logout(),
              icon: const Icon(Icons.logout, color: Colors.red),
              label: const Text("تسجيل الخروج", style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

class SyncStatusScreen extends StatelessWidget {
  const SyncStatusScreen({super.key});

  String _formatDateTime(DateTime? value) {
    if (value == null) return "لم تتم بعد";
    final hh = value.hour.toString().padLeft(2, '0');
    final mm = value.minute.toString().padLeft(2, '0');
    final ss = value.second.toString().padLeft(2, '0');
    final dd = value.day.toString().padLeft(2, '0');
    final mo = value.month.toString().padLeft(2, '0');
    final yyyy = value.year.toString();
    return "$yyyy-$mo-$dd $hh:$mm:$ss";
  }

  @override
  Widget build(BuildContext context) {
    final inventory = context.watch<InventoryProvider>();
    final enabled = inventory.isSyncEnabled;
    final connected = inventory.isSyncConnected;
    final syncing = inventory.isSyncing;
    final pending = inventory.pendingSyncChanges;
    final lastSync = _formatDateTime(inventory.lastSyncAt);
    final lastError = inventory.syncLastError;

    final Color statusColor;
    final String statusText;
    if (!enabled) {
      statusColor = Colors.grey;
      statusText = "المزامنة غير مفعلة";
    } else if (connected) {
      statusColor = Colors.green;
      statusText = syncing ? "متصل - جارٍ الإرسال" : "متصل";
    } else {
      statusColor = Colors.orange;
      statusText = "غير متصل";
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text("حالة المزامنة"),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.circle, color: statusColor, size: 14),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        statusText,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("العمليات المعلقة: $pending", style: const TextStyle(fontSize: 15)),
                    const SizedBox(height: 8),
                    Text("آخر مزامنة ناجحة: $lastSync", style: const TextStyle(fontSize: 15)),
                    if (!enabled) ...[
                      const SizedBox(height: 8),
                      Text(
                        "سبب التعطيل: ${CloudSyncConfig.disabledReason}",
                        style: const TextStyle(fontSize: 13, color: Colors.orange),
                      ),
                    ],
                    if (lastError != null && lastError.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text("آخر خطأ: $lastError", style: const TextStyle(fontSize: 14, color: Colors.red)),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: enabled ? () => inventory.retrySyncNow() : null,
              icon: const Icon(Icons.refresh),
              label: const Text("إعادة محاولة المزامنة الآن"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green[700],
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 48),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              "ملاحظة: الصور تُرفع إلى Cloudinary، والمزامنة هنا تنقل روابط الصور مع البيانات.",
              style: TextStyle(color: Colors.grey[700]),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
// --- 7. شاشة سلة المحذوفات (Trash) ---
class MerchantTrashScreen extends StatelessWidget {
  const MerchantTrashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final inventory = context.watch<InventoryProvider>();
    final deleted = inventory.deletedMerchants;

    return Scaffold(
      appBar: AppBar(
        title: const Text("سلة المحذوفات"),
        backgroundColor: Colors.grey[800],
        foregroundColor: Colors.white,
      ),
      body: deleted.isEmpty
          ? const Center(child: Text("سلة المحذوفات فارغة", style: TextStyle(fontSize: 18, color: Colors.grey)))
          : ListView.builder(
              itemCount: deleted.length,
              itemBuilder: (context, index) {
                final m = deleted[index];
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: ListTile(
                    leading: const Icon(Icons.person_off, color: Colors.grey),
                    title: Text(m.name, style: const TextStyle(decoration: TextDecoration.lineThrough)),
                    subtitle: Text("الهاتف: ${m.phone}"),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.restore_from_trash, color: Colors.green),
                          tooltip: "استعادة",
                          onPressed: () => inventory.restoreMerchant(m.id),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_forever, color: Colors.red),
                          tooltip: "حذف نهائي",
                          onPressed: () => utils.showDeleteConfirm(context, "التاجر نهائياً", m.name, () {
                            inventory.permanentDeleteMerchant(m.id);
                          }),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

// --- 8. شاشة سلة محذوفات المسافرين ---
class TravelerTrashScreen extends StatelessWidget {
  const TravelerTrashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final inventory = context.watch<InventoryProvider>();
    final deleted = inventory.deletedTravelers;

    return Scaffold(
      appBar: AppBar(
        title: const Text("سلة محذوفات المسافرين"),
        backgroundColor: Colors.grey[800],
        foregroundColor: Colors.white,
      ),
      body: deleted.isEmpty
          ? const Center(child: Text("سلة المحذوفات فارغة", style: TextStyle(fontSize: 18, color: Colors.grey)))
          : ListView.builder(
              itemCount: deleted.length,
              itemBuilder: (context, index) {
                final t = deleted[index];
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: ListTile(
                    leading: const Icon(Icons.person_off, color: Colors.grey),
                    title: Text(t.name, style: const TextStyle(decoration: TextDecoration.lineThrough)),
                    subtitle: Text("الهاتف: ${t.phone}"),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.restore_from_trash, color: Colors.green),
                          tooltip: "استعادة",
                          onPressed: () => inventory.restoreTraveler(t.id),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_forever, color: Colors.red),
                          tooltip: "حذف نهائي",
                          onPressed: () => utils.showDeleteConfirm(context, "المسافر نهائياً", t.name, () {
                            inventory.permanentDeleteTraveler(t.id);
                          }),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

