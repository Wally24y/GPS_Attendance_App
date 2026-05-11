import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

class RegistrationScreen extends StatefulWidget {
  final String role;
  final String email;

  const RegistrationScreen({
    super.key,
    required this.role,
    required this.email,
  });

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _formKey = GlobalKey<FormState>();

  final nameController = TextEditingController();
  final phoneController = TextEditingController();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final regNoController = TextEditingController();

  bool isLoading = false;
  bool obscurePassword = true;

  final List<String> courses = ["BBIT", "BCOM", "BSC IT"];
  final List<String> departments = [
    "Computer Science",
    "Business & Economics",
    "Social Sciences",
    "Mathematics",
  ];
  final List<String> yearList = ["1", "2", "3", "4", "5", "6"];

  String? selectedCourse;
  String? selectedDepartment;
  String? selectedYear;

  Future<String> _getDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    String? id = prefs.getString('device_id');
    if (id == null) {
      id = const Uuid().v4();
      await prefs.setString('device_id', id);
    }
    return id;
  }

  Future<void> handleSubmit() async {
    if (!_formKey.currentState!.validate()) return;

    final isStudent = widget.role == "Student";

    if (isStudent && (selectedCourse == null || selectedYear == null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please select course and year")),
      );
      return;
    }

    if (!isStudent && selectedDepartment == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please select a department")),
      );
      return;
    }

    setState(() => isLoading = true);

    try {
      final email = emailController.text.trim();
      final password = passwordController.text.trim();
      final name = nameController.text.trim();
      final phone = phoneController.text.trim();
      final loginId = regNoController.text.trim().toUpperCase();

      // ✅ FIX: Sanitize ID for Firestore Document Path
      final safeDocId = loginId.replaceAll('/', '_');

      final existing = await FirebaseFirestore.instance
          .collection('login_index')
          .doc(safeDocId) // Use sanitized ID
          .get();

      if (existing.exists) throw "This ID is already registered";

      final userCred = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(email: email, password: password);

      final user = userCred.user;
      if (user == null) throw "User creation failed";

      final deviceId = await _getDeviceId();

      final userData = {
        'uid': user.uid,
        'name': name,
        'phone': phone,
        'email': email,
        'role': widget.role,
        'deviceId': deviceId,
        'deviceStatus': "verified",
        'newDeviceId': null,
        'deviceChanged': false,
        'createdAt': FieldValue.serverTimestamp(),
      };

      if (isStudent) {
        userData.addAll({
          'studentId': loginId, // Keep original slash in the data field
          'course': selectedCourse ?? "",
          'year': selectedYear ?? "",
        });
      } else {
        userData.addAll({
          'teacherId': loginId, // Keep original slash in the data field
          'department': selectedDepartment ?? "",
        });
      }

      await FirebaseFirestore.instance.collection('users').doc(user.uid).set(userData);

      // ✅ FIX: Save to login_index using sanitized ID
      await FirebaseFirestore.instance.collection('login_index').doc(safeDocId).set({
        'email': email,
        'role': widget.role,
        'uid': user.uid,
        'actualId': loginId, // Store original format for reference
      });

      if (isStudent && selectedCourse != null) {
        await FirebaseMessaging.instance.subscribeToTopic(selectedCourse!);
      }

      await user.sendEmailVerification();
      await FirebaseAuth.instance.signOut();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Verify email to continue")),
      );
      Navigator.pop(context);
    } catch (e) {
      try { await FirebaseAuth.instance.currentUser?.delete(); } catch (_) {}
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isStudent = widget.role == "Student";
    final borderStyle = OutlineInputBorder(borderRadius: BorderRadius.circular(12));

    return Scaffold(
      backgroundColor: const Color(0xFFF0F4F8),
      appBar: AppBar(
        title: Text(isStudent ? "Student Registration" : "Teacher Registration"),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              TextFormField(
                controller: nameController,
                decoration: InputDecoration(labelText: "Full Name", border: borderStyle),
                validator: (v) => v!.isEmpty ? "Required" : null,
              ),
              const SizedBox(height: 15),
              TextFormField(
                controller: phoneController,
                decoration: InputDecoration(labelText: "Phone", border: borderStyle),
                validator: (v) => v!.isEmpty ? "Required" : null,
              ),
              const SizedBox(height: 15),
              TextFormField(
                controller: emailController,
                decoration: InputDecoration(labelText: "Email", border: borderStyle),
                validator: (v) => v!.contains('@') ? null : "Invalid email",
              ),
              const SizedBox(height: 15),
              TextFormField(
                controller: passwordController,
                obscureText: obscurePassword,
                decoration: InputDecoration(
                  labelText: "Password",
                  border: borderStyle,
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscurePassword ? Icons.visibility_off : Icons.visibility,
                    ),
                    onPressed: () {
                      setState(() {
                        obscurePassword = !obscurePassword;
                      });
                    },
                  ),
                ),
              ),
              const SizedBox(height: 15),
              TextFormField(
                controller: regNoController,
                decoration: InputDecoration(
                  labelText: isStudent ? "Registration Number" : "Teacher ID",
                  border: borderStyle,
                ),
                validator: (v) => v!.isEmpty ? "Required" : null,
              ),
              const SizedBox(height: 15),
              if (isStudent) ...[
                DropdownButtonFormField<String>(
                  value: selectedCourse,
                  hint: const Text("Select Course"),
                  items: courses.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                  onChanged: (v) => setState(() => selectedCourse = v),
                  decoration: InputDecoration(border: borderStyle),
                ),
                const SizedBox(height: 15),
                DropdownButtonFormField<String>(
                  value: selectedYear,
                  hint: const Text("Select Year of Study"),
                  items: yearList.map((y) => DropdownMenuItem(value: y, child: Text("Year $y"))).toList(),
                  onChanged: (v) => setState(() => selectedYear = v),
                  decoration: InputDecoration(border: borderStyle),
                ),
              ] else ...[
                DropdownButtonFormField<String>(
                  value: selectedDepartment,
                  hint: const Text("Select Department"),
                  items: departments.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
                  onChanged: (v) => setState(() => selectedDepartment = v),
                  decoration: InputDecoration(border: borderStyle),
                ),
              ],
              const SizedBox(height: 30),
              isLoading
                  ? const CircularProgressIndicator()
                  : Center(
                child: SizedBox(
                  width: MediaQuery.of(context).size.width * 0.4,
                  height: 50,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: handleSubmit,
                    child: const Text("CREATE ACCOUNT", style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}