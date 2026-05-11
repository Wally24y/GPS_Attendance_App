import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'teacher/teacher_dashboard.dart';
import 'student/student_dashboard.dart';
import 'registration_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final idController = TextEditingController();
  final passwordController = TextEditingController();

  String role = 'Student';
  bool isLoading = false;
  bool obscurePassword = true;

  Future<void> handleLogin() async {
    if (idController.text.isEmpty || passwordController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please fill all fields")),
      );
      return;
    }

    setState(() => isLoading = true);

    try {
      final enteredId = idController.text.trim().toUpperCase();

      // ✅ FIX: Sanitize ID to match the registration format
      final safeLoginId = enteredId.replaceAll('/', '_');

      final indexDoc = await FirebaseFirestore.instance
          .collection('login_index')
          .doc(safeLoginId) // Search using sanitized ID
          .get();

      if (!indexDoc.exists) throw "ID not found";

      final data = indexDoc.data() as Map<String, dynamic>;
      final email = (data['email'] ?? '').toString();
      final dbRole = (data['role'] ?? '').toString();

      if (email.isEmpty) throw "Account email missing";
      if (dbRole.toLowerCase() != role.toLowerCase()) throw "Wrong role selected";

      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: passwordController.text.trim(),
      );

      final user = cred.user;
      if (user == null) throw "Login failed";

      if (!user.emailVerified) {
        await FirebaseAuth.instance.signOut();
        throw "Please verify your email first";
      }
      // 🔥 NEW: DEVICE APPROVAL LOGIC
// If they reach here, they are logged in AND verified.
      if (dbRole.toLowerCase() == 'student') {
        final studentDocRef = FirebaseFirestore.instance.collection('users').doc(user.uid);
        final studentSnap = await studentDocRef.get();

        if (studentSnap.exists) {
          final studentData = studentSnap.data() as Map<String, dynamic>;

          // Check if there is a new device waiting for approval
          if (studentData['deviceStatus'] == 'pending_verification' && studentData['newDeviceId'] != null) {
            await studentDocRef.update({
              'deviceStatus': 'verified',
              'deviceId': studentData['newDeviceId'], // Make the new device the permanent one
              'newDeviceId': FieldValue.delete(),    // Clean up
            });

            // Optional: Notify the user
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("New device verified successfully!"), backgroundColor: Colors.green),
              );
            }
          }
        }
      }
      final destination = dbRole.toLowerCase() == 'teacher'
          ? const TeacherDashboard()
          : const StudentDashboard();

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => destination),
      );
    } on FirebaseAuthException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message ?? "Auth error")),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }
  @override
  Widget build(BuildContext context) {
    String idLabel = role == 'Teacher' ? "Teacher ID" : "Student ID";

    return Scaffold(
      backgroundColor: const Color(0xFFF0F4F8),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            children: [
              const SizedBox(height: 80),
              const Text(
                "GPS Attendance App",
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
              ),
              const Text(
                "Login to your account",
                style: TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 40),
              TextField(
                controller: idController,
                decoration: InputDecoration(
                  labelText: idLabel,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: passwordController,
                obscureText: obscurePassword,
                decoration: InputDecoration(
                  labelText: "Password",
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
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
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                value: role,
                items: ['Student', 'Teacher']
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (val) => setState(() => role = val!),
                decoration: InputDecoration(
                  labelText: "Role",
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 40),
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
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: handleLogin,
                    child: const Text("Login"),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              // FORGOT PASSWORD
              TextButton(
                onPressed: () async {
                  final idController = TextEditingController();

                  await showDialog(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text("Reset Password"),
                      content: TextField(
                        controller: idController,
                        decoration: const InputDecoration(
                          labelText: "Enter Student/Teacher ID",
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text("Cancel"),
                        ),
                        ElevatedButton(
                          onPressed: () async {
                            try {
                              final enteredId = idController.text.trim().toUpperCase().replaceAll('/', '_');

                              final doc = await FirebaseFirestore.instance
                                  .collection('login_index')
                                  .doc(enteredId)
                                  .get();

                              if (!doc.exists) {
                                throw "ID not found";
                              }

                              final email = doc.data()!['email'];

                              await FirebaseAuth.instance.sendPasswordResetEmail(
                                email: email,
                              );

                              if (context.mounted) {
                                Navigator.pop(context);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text("Reset link sent to registered email"),
                                    backgroundColor: Colors.green,
                                  ),
                                );
                              }
                            } catch (e) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(e.toString())),
                              );
                            }
                          },
                          child: const Text("Send"),
                        ),
                      ],
                    ),
                  );
                },
                child: const Text(
                  "Forgot Password?",
                  style: TextStyle(color: Colors.redAccent),
                ),
              ),
              TextButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RegistrationScreen(role: role, email: ""),
                    ),
                  );
                },
                child: const Text("Don't have an account? Sign Up"),
              ),
            ],
          ),
        ),
      ),
    );
  }
}