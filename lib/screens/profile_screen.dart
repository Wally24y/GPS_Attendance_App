import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

class ProfileScreen extends StatefulWidget {
  final String role;

  const ProfileScreen({super.key, required this.role});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();

  bool _isEditing = false;
  bool _isLoading = true;

  File? _imageFile;
  String? _photoUrl;

  late TextEditingController _nameController;
  late TextEditingController _emailController;
  late TextEditingController _phoneController;
  late TextEditingController _idController;
  late TextEditingController _deptController;

  String? _selectedYear;
  final List<String> _yearList = ["1", "2", "3", "4", "5", "6"];

  @override
  void initState() {
    super.initState();

    _nameController = TextEditingController();
    _emailController = TextEditingController();
    _phoneController = TextEditingController();
    _idController = TextEditingController();
    _deptController = TextEditingController();

    _loadUserData();
  }

  // ==========================
  // LOAD USER DATA (ROLE SAFE)
  // ==========================
  Future<void> _loadUserData() async {
    final user = FirebaseAuth.instance.currentUser;

    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(user!.uid)
        .get();

    if (doc.exists) {
      final data = doc.data() as Map<String, dynamic>;

      final bool isTeacher = widget.role == "Teacher";

      setState(() {
        _nameController.text = data['name'] ?? '';
        _emailController.text = data['email'] ?? '';
        _phoneController.text = data['phone'] ?? '';
        _photoUrl = data['photoUrl'];

        if (!isTeacher) {
          _idController.text = data['studentId'] ?? '';
        }

        if (isTeacher) {
          _deptController.text = data['department'] ?? '';
        } else {
          _deptController.text = data['course'] ?? '';
        }
        _selectedYear = data['year']?.toString();

        _isLoading = false;
      });
    }
  }

  Future<void> deleteUserAccount() async {
    try {
      User? user = FirebaseAuth.instance.currentUser;
      String uid = user!.uid;

      await FirebaseFirestore.instance.collection('users').doc(uid).delete();
      await user.delete();

      debugPrint("User fully wiped from Auth and Firestore");
    } catch (e) {
      debugPrint("Error deleting user: $e");
    }
  }

  // ==========================
  // PICK IMAGE
  // ==========================
  Future<void> _pickImage() async {
    if (!_isEditing) return;

    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);

    if (picked != null) {
      setState(() {
        _imageFile = File(picked.path);
      });
    }
  }

  // ==========================
  // UPLOAD IMAGE
  // ==========================
  Future<String?> _uploadImage(File file) async {
    try {
      final user = FirebaseAuth.instance.currentUser;

      final ref = FirebaseStorage.instance
          .ref()
          .child("profile_pictures")
          .child("${user!.uid}.jpg");

      final uploadTask = await ref.putFile(file);

      if (uploadTask.state == TaskState.success) {
        return await ref.getDownloadURL();
      } else {
        throw "Upload failed";
      }
    } catch (e) {
      throw "Image upload error: $e";
    }
  }

  // ==========================
  // SAVE PROFILE
  // ==========================
  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    final user = FirebaseAuth.instance.currentUser;

    try {
      String? uploadedUrl = _photoUrl;

      if (_imageFile != null) {
        uploadedUrl = await _uploadImage(_imageFile!);
      }

      final updateData = {
        'phone': _phoneController.text.trim(),
        'photoUrl': uploadedUrl,
      };

      if (widget.role == "Student") {
        updateData['year'] = _selectedYear;
      }

      await FirebaseFirestore.instance
          .collection('users')
          .doc(user!.uid)
          .update(updateData);

      setState(() {
        _photoUrl = uploadedUrl;
        _imageFile = null;
        _isEditing = false;
        _isLoading = false;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text("Profile updated successfully ✔",
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      setState(() => _isLoading = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "Update failed: $e",
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _idController.dispose();
    _deptController.dispose();
    super.dispose();
  }

  // ==========================
  // UI
  // ==========================
  @override
  Widget build(BuildContext context) {
    final bool isTeacher = widget.role == "Teacher";

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return Scaffold(
        backgroundColor: const Color(0xFFE3F2FD), // light blue screen background
        body: Form(
          key: _formKey,
          child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // PROFILE IMAGE
          Center(
            child: GestureDetector(
              onTap: _pickImage,
              child: CircleAvatar(
                radius: 55,
                backgroundColor: const Color(0xFF81C784),
                backgroundImage: _imageFile != null
                    ? FileImage(_imageFile!)
                    : (_photoUrl != null && _photoUrl!.isNotEmpty
                    ? NetworkImage(_photoUrl!)
                    : null),
                child: (_imageFile == null &&
                    (_photoUrl == null || _photoUrl!.isEmpty))
                    ? const Icon(Icons.camera_alt,
                    size: 40, color: Colors.white)
                    : null,
              ),
            ),
          ),

          const SizedBox(height: 10),

          Center(
            child: Text(
              widget.role,
            style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF2E7D32),),
            ),
          ),

          const SizedBox(height: 30),
          _buildField(
            label: "Full Name",
            controller: _nameController,
            isLocked: true,
          ),
          _buildField(
            label: isTeacher ? "Department" : "Course",
            controller: _deptController,
            isLocked: true,
          ),

          _buildField(
            label: "University Email",
            controller: _emailController,
            isLocked: true,
          ),

          _buildField(
            label: "Phone Number",
            controller: _phoneController,
            isLocked: !_isEditing,
          ),

          if (!isTeacher) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _selectedYear,
              items: _yearList
                  .map((y) => DropdownMenuItem(
                value: y,
                child: Text("Year $y"),
              ))
                  .toList(),
              onChanged:
              _isEditing ? (v) => setState(() => _selectedYear = v) : null,
              decoration: InputDecoration(
                labelText: "Year of Study",
                border: const OutlineInputBorder(),
                filled: !_isEditing,
                fillColor: _isEditing
                    ? Colors.white
                    : const Color(0xFFE3F2FD),
              ),
            ),
          ],

          const SizedBox(height: 30),

          ElevatedButton(
            onPressed: _isEditing
                ? _saveProfile
                : () => setState(() => _isEditing = true),
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(double.infinity, 50),
              backgroundColor:
              _isEditing ? Colors.green : Colors.blueAccent,
              foregroundColor: Colors.white,
            ),
            child: Text(_isEditing ? "Save Changes" : "Edit Profile"),
          ),
        ],
      ),)
    );
  }

  Widget _buildField({
    required String label,
    required TextEditingController controller,
    required bool isLocked,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: TextFormField(
        controller: controller,
        readOnly: isLocked,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: isLocked
              ?  const Color(0xFFE3F2FD) // light blue for locked
              : const Color(0xFFBBDEFB)     // editable fields
        ),
      ),
    );
  }
}