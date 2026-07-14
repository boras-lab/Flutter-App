import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:dio/dio.dart';

class OCRScreen extends StatefulWidget {
  final String token;
  final String employeeName; // <-- Added to catch the name from Hub

  const OCRScreen({
    super.key,
    required this.token,
    required this.employeeName // <-- Required in constructor
  });

  @override
  State<OCRScreen> createState() => _OCRScreenState();
}

class _OCRScreenState extends State<OCRScreen> {
  final picker = ImagePicker();
  File? image;
  bool loading = false;
  Map<String, dynamic>? invoice;
  String status = "";

  Future pickImage() async {
    final XFile? file = await picker.pickImage(source: ImageSource.gallery);
    if (file == null) return;
    setState(() {
      image = File(file.path);
    });
  }

  Future takePhoto() async {
    final XFile? file = await picker.pickImage(source: ImageSource.camera);
    if (file == null) return;
    setState(() {
      image = File(file.path);
    });
  }

  Future uploadInvoice() async {
    if (image == null) return;

    setState(() {
      loading = true;
      status = "Processing...";
    });

    try {
      Dio dio = Dio();

      FormData formData = FormData.fromMap({
        "file": await MultipartFile.fromFile(image!.path),
        "uploader_name": widget.employeeName // <-- Send the name to FastAPI!
      });

      Options options = Options(
        headers: {
          "Authorization": "Bearer ${widget.token}",
        },
      );

      Response response = await dio.post(
        "http://10.60.98.147:8000/upload-invoice/",
        data: formData,
        options: options,
      );

      var data = response.data["data_extracted"];

      setState(() {
        invoice = data;
        status = response.data["message"];
      });

    } catch (e) {
      if (e is DioException && e.response?.statusCode == 401) {
        status = "Session expired. Please log in again.";
      } else {
        status = e.toString();
      }
    }

    setState(() {
      loading = false;
    });
  }

  Widget info(String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
              width: 120,
              child: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.bold),
              )),
          Expanded(
            child: Text(
              value,
            ),
          )
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Invoice OCR"),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Container(
              height: 250,
              width: double.infinity,
              decoration: BoxDecoration(border: Border.all()),
              child: image == null
                  ? const Center(child: Text("No image"))
                  : Image.file(image!, fit: BoxFit.cover),
            ),
            const SizedBox(height: 15),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                ElevatedButton.icon(
                    onPressed: takePhoto,
                    icon: const Icon(Icons.camera_alt),
                    label: const Text("Camera")),
                ElevatedButton.icon(
                    onPressed: pickImage,
                    icon: const Icon(Icons.image),
                    label: const Text("Gallery")),
              ],
            ),
            const SizedBox(height: 15),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                  onPressed: uploadInvoice,
                  icon: const Icon(Icons.cloud_upload),
                  label: const Text("Process Invoice")),
            ),
            const SizedBox(height: 15),
            if (loading) const CircularProgressIndicator(),
            if (invoice != null)
              Expanded(
                child: SingleChildScrollView(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(15),
                      child: Column(
                        children: [
                          info("Invoice", invoice!['nakladnaya'] ?? ""),
                          info("Supplier", invoice!['postavshik'] ?? ""),
                          info("Buyer", invoice!['pokupatel'] ?? ""),
                          info("Truck", invoice!['avtomashina'] ?? ""),
                          info("Warehouse", invoice!['sklad_name'] ?? ""),
                          info("Driver", invoice!['voditel'] ?? ""),
                          info("Product", invoice!['product_name'] ?? ""),
                          info("Quantity", invoice!['quantity']?.toString() ?? "")
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Text(
              status,
              style: TextStyle(
                  color: status.toLowerCase().contains("failed") || status.toLowerCase().contains("expired")
                      ? Colors.red
                      : Colors.green,
                  fontWeight: FontWeight.bold),
            )
          ],
        ),
      ),
    );
  }
}