import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import '../providers/inventory_provider.dart';
import '../models/app_models.dart';

class ReceivedInvoiceScreen extends StatefulWidget {
  const ReceivedInvoiceScreen({super.key});

  @override
  State<ReceivedInvoiceScreen> createState() => _ReceivedInvoiceScreenState();
}

class _ReceivedInvoiceScreenState extends State<ReceivedInvoiceScreen> {
  Future<void> _generateAndSharePDF(BuildContext context) async {
    final inventoryProvider = Provider.of<InventoryProvider>(context, listen: false);
    final allInvoiceGoods = inventoryProvider.allInvoiceGoods;

    if (allInvoiceGoods.isEmpty) return;

    final pdf = pw.Document();

    pdf.addPage(
      pw.Page(
        textDirection: pw.TextDirection.rtl,
        build: (pw.Context context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('فاتورة الاستلام', style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 20),
                pw.Table(
              border: pw.TableBorder.all(),
              children: [
                pw.TableRow(
                  children: [
                    pw.Text('الاسم', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text('الكود', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text('الوزن (kg)', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text('الكمية', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text('المسافر', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text('التاريخ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text('الحالة', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                  ],
                ),
                ...allInvoiceGoods.map((good) {
                  final travelerName = good.travelerId != null
                      ? inventoryProvider.travelers.firstWhere((t) => t.id == good.travelerId, orElse: () => Traveler(id: '', name: 'غير محدد', phone: '', code: '', dateAdded: '')).name
                      : 'غير محدد';
                  return pw.TableRow(
                    children: [
                      pw.Text(good.name),
                      pw.Text(good.itemCode),
                      pw.Text(good.weight.toString()),
                      pw.Text(good.quantity.toString()),
                      pw.Text(travelerName),
                      pw.Text(good.dateReceived ?? good.dateAdded),
                      pw.Text(
                        good.status == 'inventoried' ? 'تم الجرد' :
                        good.status == 'received' ? 'تم الاستلام' :
                        'قيد الاستلام'
                      ),
                    ],
                  );
                }),
              ],
            ),
          ],
        ),
      ),
    );

    final output = await getTemporaryDirectory();
    final file = File('${output.path}/received_invoice.pdf');
    await file.writeAsBytes(await pdf.save());

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: 'فاتورة الاستلام',
      ),
    );
  }

  void _confirmInventory() {
    Provider.of<InventoryProvider>(context, listen: false).confirmAllInventory();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم تأكيد الجرد لجميع السلع')),
    );
  }

  void _deleteReceivedGood(BuildContext context, String goodId, String goodName) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('تأكيد الحذف'),
          content: Text('هل أنت متأكد من حذف "$goodName"؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () {
                Provider.of<InventoryProvider>(context, listen: false).deleteReceivedGood(goodId);
                Navigator.of(context).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تم حذف السلعة')),
                );
              },
              child: const Text('حذف'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('فاتورة الاستلام'),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () => _generateAndSharePDF(context),
          ),
          IconButton(
            icon: const Icon(Icons.inventory),
            onPressed: _confirmInventory,
          ),
        ],
      ),
      body: Consumer<InventoryProvider>(
        builder: (context, inventoryProvider, child) {
          final allInvoiceGoods = inventoryProvider.allInvoiceGoods;

          if (allInvoiceGoods.isEmpty) {
            return const Center(
              child: Text('لا توجد سلع في الفاتورة'),
            );
          }

          return SingleChildScrollView(
            child: Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columns: const [
                      DataColumn(label: Text('الاسم')),
                      DataColumn(label: Text('الكود')),
                      DataColumn(label: Text('الوزن (kg)')),
                      DataColumn(label: Text('الكمية')),
                      DataColumn(label: Text('المسافر')),
                      DataColumn(label: Text('التاريخ')),
                      DataColumn(label: Text('الحالة')),
                      DataColumn(label: Text('إجراءات')),
                    ],
                    rows: allInvoiceGoods.map((good) {
                      final travelerName = good.travelerId != null
                          ? inventoryProvider.travelers.firstWhere((t) => t.id == good.travelerId, orElse: () => Traveler(id: '', name: 'غير محدد', phone: '', code: '', dateAdded: '')).name
                          : 'غير محدد';
                      return DataRow(
                        color: good.status == 'received' || good.status == 'inventoried'
                            ? WidgetStateProperty.all(Colors.green[100])
                            : null,
                        cells: [
                          DataCell(Text(good.name)),
                          DataCell(Text(good.itemCode)),
                          DataCell(Text(good.weight.toString())),
                          DataCell(Text(good.quantity.toString())),
                          DataCell(Text(travelerName)),
                          DataCell(Text(good.dateReceived ?? good.dateAdded)),
                          DataCell(Text(
                            good.status == 'inventoried' ? 'تم الجرد' :
                            good.status == 'received' ? 'تم الاستلام' :
                            'قيد الاستلام'
                          )),
                          DataCell(
                            good.status == 'received' || good.status == 'inventoried'
                                ? IconButton(
                                    icon: const Icon(Icons.delete, color: Colors.red),
                                    onPressed: () => _deleteReceivedGood(context, good.id, good.name),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      );
                    }).toList(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Text(
                    'إجمالي السلع: ${allInvoiceGoods.length}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
