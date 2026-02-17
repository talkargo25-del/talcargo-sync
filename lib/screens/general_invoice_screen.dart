import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:io';

class InvoiceItem {
  String name;
  String code;
  double weight;
  int quantity;
  double unitPrice;
  bool pricedByWeight;
  String? imageUrl;

  InvoiceItem({
    required this.name,
    this.code = '',
    this.weight = 0.0,
    this.quantity = 1,
    this.unitPrice = 0.0,
    this.pricedByWeight = false,
    this.imageUrl,
  });

  double get total => pricedByWeight ? (weight * quantity) * unitPrice : quantity * unitPrice;
}

class GeneralInvoiceScreen extends StatefulWidget {
  const GeneralInvoiceScreen({super.key});

  @override
  State<GeneralInvoiceScreen> createState() => _GeneralInvoiceScreenState();
}

class _GeneralInvoiceScreenState extends State<GeneralInvoiceScreen> {
  List<InvoiceItem> items = [];
  final TextEditingController nameController = TextEditingController();
  final TextEditingController codeController = TextEditingController();
  final TextEditingController weightController = TextEditingController();
  final TextEditingController qtyController = TextEditingController();
  final TextEditingController priceController = TextEditingController();
  bool pricedByWeight = false;
  File? _selectedImage;
  String? _imageUrl;

  double get totalAmount => items.fold(0, (sum, item) => sum + item.total);

  double get totalWeight => items.fold(0, (sum, item) => sum + (item.weight * item.quantity));

  Future<String?> _uploadToCloudinary(File imageFile, String folder) async {
    try {
      const cloudName = 'dfoqjv8np';
      const uploadPreset = 'talcargo_unsigned';
      final endpoint = Uri.parse('https://api.cloudinary.com/v1_1/$cloudName/image/upload');

      final request = http.MultipartRequest('POST', endpoint)
        ..fields['upload_preset'] = uploadPreset
        ..fields['folder'] = folder
        ..files.add(await http.MultipartFile.fromPath('file', imageFile.path));

      final response = await request.send();
      final body = await response.stream.bytesToString();
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final data = jsonDecode(body) as Map<String, dynamic>;
        return data['secure_url'] as String?;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  void _addItem() {
    if (nameController.text.isNotEmpty) {
      setState(() {
        items.add(InvoiceItem(
          name: nameController.text,
          code: codeController.text,
          weight: double.tryParse(weightController.text) ?? 0.0,
          quantity: int.tryParse(qtyController.text) ?? 1,
          unitPrice: double.tryParse(priceController.text) ?? 0.0,
          pricedByWeight: pricedByWeight,
          imageUrl: _imageUrl, // Use the uploaded image URL
        ));
        nameController.clear();
        codeController.clear();
        weightController.clear();
        qtyController.clear();
        priceController.clear();
        pricedByWeight = false; // reset for next add
        _selectedImage = null; // Clear the selected image
        _imageUrl = null; // Clear the uploaded image URL
      });
    }
  }

  void _editItem(int index) {
    final item = items[index];
    nameController.text = item.name;
    codeController.text = item.code;
    weightController.text = item.weight.toString();
    qtyController.text = item.quantity.toString();
    priceController.text = item.unitPrice.toString();
    pricedByWeight = item.pricedByWeight;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("تعديل العنصر"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameController, decoration: const InputDecoration(labelText: "الاسم")),
            TextField(controller: codeController, decoration: const InputDecoration(labelText: "الكود")),
            TextField(controller: weightController, decoration: const InputDecoration(labelText: "الوزن (kg)"), keyboardType: TextInputType.number),
            TextField(controller: qtyController, decoration: const InputDecoration(labelText: "الكمية"), keyboardType: TextInputType.number),
            TextField(controller: priceController, decoration: const InputDecoration(labelText: "سعر الوحدة"), keyboardType: TextInputType.number),
            CheckboxListTile(
              title: const Text("التسعير بالوزن"),
              value: pricedByWeight,
              onChanged: (value) => setState(() => pricedByWeight = value ?? false),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              nameController.clear();
              codeController.clear();
              weightController.clear();
              qtyController.clear();
              priceController.clear();
              pricedByWeight = false;
              Navigator.pop(ctx);
            },
            child: const Text("إلغاء"),
          ),
          ElevatedButton(
            onPressed: () {
              setState(() {
                item.name = nameController.text;
                item.code = codeController.text;
                item.weight = double.tryParse(weightController.text) ?? 0.0;
                item.quantity = int.tryParse(qtyController.text) ?? 1;
                item.unitPrice = double.tryParse(priceController.text) ?? 0.0;
                item.pricedByWeight = pricedByWeight;
                nameController.clear();
                codeController.clear();
                weightController.clear();
                qtyController.clear();
                priceController.clear();
                pricedByWeight = false;
              });
              Navigator.pop(ctx);
            },
            child: const Text("تحديث"),
          ),
        ],
      ),
    );
  }

  void _deleteItem(int index) {
    setState(() {
      items.removeAt(index);
    });
  }

  void _editField(int index, String field) {
    final item = items[index];
    final controller = TextEditingController(
      text: field == 'quantity'
          ? item.quantity.toString()
          : field == 'weight'
              ? item.weight.toString()
              : item.unitPrice.toString(),
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(field == 'quantity'
            ? "تعديل الكمية"
            : field == 'weight'
                ? "تعديل الوزن"
                : "تعديل السعر"),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            labelText: field == 'quantity'
                ? "الكمية"
                : field == 'weight'
                    ? "الوزن (kg)"
                    : "سعر الوحدة",
          ),
          keyboardType: TextInputType.number,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("إلغاء"),
          ),
          ElevatedButton(
            onPressed: () {
              final value = field == 'quantity'
                  ? int.tryParse(controller.text)
                  : double.tryParse(controller.text);
              if (value == null || value <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("القيمة يجب أن تكون رقم موجب")),
                );
                return;
              }
              setState(() {
                if (field == 'quantity') {
                  item.quantity = value as int;
                } else if (field == 'weight') {
                  item.weight = value as double;
                } else {
                  item.unitPrice = value as double;
                }
              });
              Navigator.pop(ctx);
            },
            child: const Text("حفظ"),
          ),
        ],
      ),
    );
  }

  void _shareInvoice() {
    String text = "فاتورة عامة\n\n";
    for (var item in items) {
      text += "${item.name}: ${item.quantity} x ${item.unitPrice.toStringAsFixed(2)} = ${item.total.toStringAsFixed(2)} DA\n";
    }
    text += "\nالمجموع الكلي: ${totalAmount.toStringAsFixed(2)} DA\n";
    text += "إجمالي الوزن: ${totalWeight.toStringAsFixed(2)} kg";
    SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: 'فاتورة عامة',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("فاتورة عامة"),
        backgroundColor: Colors.blue[800],
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.share), onPressed: _shareInvoice),
        ],
      ),
  body: SafeArea(
    child: SingleChildScrollView(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              children: [
                TextField(controller: nameController, decoration: const InputDecoration(labelText: "اسم العنصر")),
                TextField(controller: codeController, decoration: const InputDecoration(labelText: "الكود")),
                TextField(controller: weightController, decoration: const InputDecoration(labelText: "الوزن (kg)"), keyboardType: TextInputType.number),
                TextField(controller: qtyController, decoration: const InputDecoration(labelText: "الكمية"), keyboardType: TextInputType.number),
                TextField(controller: priceController, decoration: const InputDecoration(labelText: "سعر الوحدة"), keyboardType: TextInputType.number),
                CheckboxListTile(
                  title: const Text("التسعير بالوزن"),
                  value: pricedByWeight,
                  onChanged: (value) => setState(() => pricedByWeight = value ?? false),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: () async {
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
                          _selectedImage = File(pickedFile.path);
                        });
                      }
                    }
                  },
                  icon: const Icon(Icons.image),
                  label: const Text("إضافة صورة"),
                ),
                if (_selectedImage != null)
                  Column(
                    children: [
                      const SizedBox(height: 10),
                      Image.file(_selectedImage!, height: 100, width: 100, fit: BoxFit.cover),
                      const SizedBox(height: 10),
                      ElevatedButton(
                        onPressed: () async {
                          if (_selectedImage != null) {
                            try {
                              final downloadUrl = await _uploadToCloudinary(_selectedImage!, 'goods');
                              setState(() {
                                _imageUrl = (downloadUrl != null && downloadUrl.isNotEmpty)
                                    ? downloadUrl
                                    : _selectedImage!.path;
                              });
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم رفع الصورة بنجاح")));
                            } catch (e) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("خطأ في رفع الصورة: $e")));
                            }
                          }
                        },
                        child: const Text("رفع الصورة"),
                      ),
                    ],
                  ),
                const SizedBox(height: 10),
                ElevatedButton(onPressed: _addItem, child: const Text("إضافة عنصر")),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: const [
                DataColumn(label: Text("الاسم")),
                DataColumn(label: Text("الوزن (kg)")),
                DataColumn(label: Text("الكمية")),
                DataColumn(label: Text("سعر الوحدة")),
                DataColumn(label: Text("المجموع")),
                DataColumn(label: Text("إجراءات")),
              ],
              rows: items.asMap().entries.map((entry) {
                final index = entry.key;
                final item = entry.value;
                return DataRow(
                  cells: [
                    DataCell(Text(item.name, softWrap: true)),
                    DataCell(
                      InkWell(
                        onTap: () => _editField(index, 'weight'),
                        child: Text(item.weight.toString(), softWrap: true),
                      ),
                    ),
                    DataCell(
                      InkWell(
                        onTap: () => _editField(index, 'quantity'),
                        child: Text(item.quantity.toString(), softWrap: true),
                      ),
                    ),
                    DataCell(
                      InkWell(
                        onTap: () => _editField(index, 'price'),
                        child: Text(item.unitPrice.toString(), softWrap: true),
                      ),
                    ),
                    DataCell(Text(item.total.toString(), softWrap: true)),
                    DataCell(Row(
                      children: [
                        IconButton(icon: const Icon(Icons.edit), onPressed: () => _editItem(index)),
                        IconButton(icon: const Icon(Icons.delete), onPressed: () => _deleteItem(index)),
                      ],
                    )),
                  ],
                );
              }).toList(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              children: [
                Text("المجموع الكلي: ${totalAmount.toStringAsFixed(2)} DA", style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                Text("إجمالي الوزن: ${totalWeight.toStringAsFixed(2)} kg", style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
        ],
      ),
    ),
  ),
    );
  }
}
