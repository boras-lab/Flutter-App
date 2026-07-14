import 'package:flutter/material.dart';
import 'package:dio/dio.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final TextEditingController fnameController = TextEditingController();
  final TextEditingController lnameController = TextEditingController();
  final TextEditingController emailController = TextEditingController();
  final TextEditingController phoneController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  bool isLoading = false;
  String errorMessage = "";
  String successMessage = "";

  // Default to Employee
  String selectedRole = "Employee";

  Future<void> register() async {
    setState(() {
      isLoading = true;
      errorMessage = "";
      successMessage = "";
    });

    try {
      Dio dio = Dio();
      String endpoint;
      Map<String, dynamic> params;

      // Swap the endpoint and parameter keys based on the selected role
      if (selectedRole == "Employee") {
        endpoint = "http://10.60.98.147:8001/register/employee"; //10.60.98.147:8001 is for university wifi
        params = {
          "emp_fname": fnameController.text.trim(),
          "emp_lname": lnameController.text.trim(),
          "emp_email": emailController.text.trim(),
          "emp_num": phoneController.text.trim(),
          "emp_password": passwordController.text.trim(),
        };
      } else {
        endpoint = "http://10.60.98.147:8001/register/admin";
        params = {
          "admin_fname": fnameController.text.trim(),
          "admin_lname": lnameController.text.trim(),
          "admin_email": emailController.text.trim(),
          "admin_num": phoneController.text.trim(),
          "admin_password": passwordController.text.trim(),
        };
      }

      Response response = await dio.post(endpoint, queryParameters: params);

      if (response.statusCode == 200) {
        setState(() {
          successMessage = "Registration successful! You can now log in.";
          // Optional: clear the text fields here if you want
        });
      }
    } catch (e) {
      setState(() {
        errorMessage = "Registration failed. Please try again.";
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
      appBar: AppBar(title: const Text("Register User")),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.person_add, size: 64, color: Colors.green),
                  const SizedBox(height: 20),

                  // Role Selector Dropdown
                  DropdownButtonFormField<String>(
                    value: selectedRole,
                    decoration: const InputDecoration(
                      labelText: "Account Type",
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.badge),
                    ),
                    items: ["Employee", "Admin"].map((String role) {
                      return DropdownMenuItem<String>(
                        value: role,
                        child: Text(role),
                      );
                    }).toList(),
                    onChanged: (String? newValue) {
                      setState(() {
                        selectedRole = newValue!;
                      });
                    },
                  ),
                  const SizedBox(height: 15),

                  TextField(
                    controller: fnameController,
                    decoration: const InputDecoration(
                        labelText: "First Name",
                        border: OutlineInputBorder()
                    ),
                  ),
                  const SizedBox(height: 15),

                  TextField(
                    controller: lnameController,
                    decoration: const InputDecoration(
                        labelText: "Last Name",
                        border: OutlineInputBorder()
                    ),
                  ),
                  const SizedBox(height: 15),

                  TextField(
                    controller: emailController,
                    decoration: const InputDecoration(
                        labelText: "Email",
                        border: OutlineInputBorder()
                    ),
                    keyboardType: TextInputType.emailAddress,
                  ),
                  const SizedBox(height: 15),

                  TextField(
                    controller: phoneController,
                    decoration: const InputDecoration(
                        labelText: "Phone Number",
                        border: OutlineInputBorder()
                    ),
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: 15),

                  TextField(
                    controller: passwordController,
                    decoration: const InputDecoration(
                        labelText: "Password",
                        border: OutlineInputBorder()
                    ),
                    obscureText: true,
                  ),
                  const SizedBox(height: 20),

                  if (errorMessage.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 15),
                      child: Text(errorMessage, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                    ),

                  if (successMessage.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 15),
                      child: Text(successMessage, style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
                    ),

                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
                      onPressed: isLoading ? null : register,
                      child: isLoading
                          ? const CircularProgressIndicator(color: Colors.white)
                          : const Text("Register", style: TextStyle(fontSize: 16, color: Colors.white)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}