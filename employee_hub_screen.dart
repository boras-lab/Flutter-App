import 'package:flutter/material.dart';
import 'login_screen.dart';
import 'ocr_screen.dart';

// Scalable Feature Model
class HubFeature {
  final String title;
  final IconData icon;
  final Color backgroundColor;
  final void Function(BuildContext context, String token, String employeeName) onNavigate;

  HubFeature({
    required this.title,
    required this.icon,
    required this.backgroundColor,
    required this.onNavigate,
  });
}

class EmployeeHubScreen extends StatelessWidget {
  final String token;
  final String employeeName;

  const EmployeeHubScreen({
    super.key,
    required this.token,
    required this.employeeName
  });

  @override
  Widget build(BuildContext context) {

    // Only the OCR Feature remains in this list
    final List<HubFeature> availableFeatures = [
      HubFeature(
        title: "Run OCR Report",
        icon: Icons.document_scanner,
        backgroundColor: Colors.blue.shade50,
        onNavigate: (context, token, employeeName) {
          Navigator.push(
            context,
            MaterialPageRoute(
                builder: (context) => OCRScreen(token: token, employeeName: employeeName)
            ),
          );
        },
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text("Welcome, $employeeName"),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => const LoginScreen()),
              );
            },
          )
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: GridView.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2, // Keeps the grid structure so the single button doesn't stretch too wide
            crossAxisSpacing: 16.0,
            mainAxisSpacing: 16.0,
            childAspectRatio: 1.0,
          ),
          itemCount: availableFeatures.length,
          itemBuilder: (context, index) {
            final feature = availableFeatures[index];

            return InkWell(
              onTap: () => feature.onNavigate(context, token, employeeName),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                decoration: BoxDecoration(
                  color: feature.backgroundColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(feature.icon, size: 48, color: Colors.black87),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8.0),
                      child: Text(
                        feature.title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}