import 'package:flutter/material.dart';

void showDeleteConfirm(BuildContext context, String type, String name, VoidCallback onConfirm) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text("حذف $type"),
      content: Text("هل أنت متأكد من حذف $type '$name'؟\nسيتم حذف جميع البيانات المرتبطة به."),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("إلغاء")),
        ElevatedButton(
          onPressed: () {
            onConfirm();
            Navigator.pop(ctx);
          },
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
          child: const Text("حذف"),
        ),
      ],
    ),
  );
}
