import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'employee_hub_screen.dart';
import 'admin_hub_screen.dart'; // Import the Admin Hub
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController emailController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  bool isLoading = false;
  String errorMessage = "";
  String selectedRole = "Employee"; // Default role

  Future<void> login() async {
    setState(() {
      isLoading = true;
      errorMessage = "";
    });

    try {
      Dio dio = Dio();
      String endpoint = selectedRole == "Employee"
          ? "http://10.60.98.147:8001/login/employee"
          : "http://10.60.98.147:8001/login/admin";

      // Dynamically set keys based on role
      Map<String, dynamic> params = selectedRole == "Employee"
          ? {
        "emp_email": emailController.text.trim(),
        "emp_password": passwordController.text.trim(),
      }
          : {
        "admin_email": emailController.text.trim(),
        "admin_password": passwordController.text.trim(),
      };

      Response response = await dio.post(
        endpoint,
        queryParameters: params,
      );

      // Handle successful login
      String token = response.data["access_token"];

      if (mounted) {
        if (selectedRole == "Employee") {
          String empName = response.data["employee_name"];
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (context) => EmployeeHubScreen(token: token, employeeName: empName),
            ),
          );
        } else {
          // Assuming the admin endpoint sends "admin_name" or just use a placeholder
          String adminName = "Admin";
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (context) => AdminHubScreen(token: token, adminName: adminName),
            ),
          );
        }
      }
    } catch (e) {
      setState(() {
        errorMessage = "Login failed. Please check your email and password.";
      });
    } finally {
      setState(() {
        isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Login")),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_person, size: 64, color: Colors.blue),
                  const SizedBox(height: 20),

                  // Role Selector
                  DropdownButtonFormField<String>(
                    value: selectedRole,
                    decoration: const InputDecoration(labelText: "Role", border: OutlineInputBorder()),
                    items: ["Employee", "Admin"].map((role) => DropdownMenuItem(value: role, child: Text(role))).toList(),
                    onChanged: (val) => setState(() => selectedRole = val!),
                  ),
                  const SizedBox(height: 15),

                  TextField(
                    controller: emailController,
                    decoration: const InputDecoration(labelText: "Email", border: OutlineInputBorder(), prefixIcon: Icon(Icons.email)),
                  ),
                  const SizedBox(height: 15),
                  TextField(
                    controller: passwordController,
                    decoration: const InputDecoration(labelText: "Password", border: OutlineInputBorder(), prefixIcon: Icon(Icons.lock)),
                    obscureText: true,
                  ),
                  const SizedBox(height: 20),

                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: isLoading ? null : login,
                      child: isLoading ? const CircularProgressIndicator() : const Text("Login"),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (context) => const RegisterScreen())),
                    child: const Text("Don't have an account? Register here."),
                  )
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}