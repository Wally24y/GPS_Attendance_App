import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class MarkAttendanceScreen extends StatefulWidget {
  final String classId;

  const MarkAttendanceScreen({super.key, required this.classId});

  @override
  State<MarkAttendanceScreen> createState() => _MarkAttendanceScreenState();
}

class _MarkAttendanceScreenState extends State<MarkAttendanceScreen> {
  bool _isLoading = false;
  bool _gpsVerified = false;
  bool _hasSubmitted = false;
  File? _selfie;

  void _show(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red : Colors.green,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<String> _getDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    String? id = prefs.getString('device_unique_id');

    if (id == null) {
      id = const Uuid().v4();
      await prefs.setString('device_unique_id', id);
    }
    return id;
  }

  // ================= GPS =================
  Future<void> _verifyGPS() async {
    setState(() => _isLoading = true);

    try {
      final classDoc = await FirebaseFirestore.instance
          .collection('classes')
          .doc(widget.classId)
          .get();

      if (!classDoc.exists) throw "Class not found.";

      final data = classDoc.data()!;

      // Prefer session location over static class location
      final lat = data['sessionLatitude'] ?? data['latitude'];
      final lng = data['sessionLongitude'] ?? data['longitude'];

      if (lat == null || lng == null) {
        throw "Class/session location not set.";
      }

      final double targetLat = (lat as num).toDouble();
      final double targetLng = (lng as num).toDouble();
      final double radius = (data['radius'] ?? 100).toDouble();

      LocationPermission permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.deniedForever) {
        throw "Enable location permissions from settings.";
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings:
        const LocationSettings(accuracy: LocationAccuracy.high),
      );

      final distance = Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        targetLat,
        targetLng,
      );

      if (distance <= radius) {
        _gpsVerified = true;
        _show("GPS Verified ✔");
      } else {
        throw "Too far from class (${distance.toInt()}m)";
      }
    } catch (e) {
      _show(e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ================= SELFIE =================
  Future<void> _captureSelfie() async {
    try {
      final picker = ImagePicker();
      final photo = await picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        imageQuality: 25,
      );

      if (photo == null) return;

      setState(() => _selfie = File(photo.path));
    } catch (e) {
      _show("Failed to open camera", isError: true);
    }
  }

  // ================= SUBMIT =================
  Future<void> _submit() async {
    // 🔴 Restore user feedback checks
    if (_hasSubmitted) {
      _show("Already submitted for this session", isError: true);
      return;
    }

    if (!_gpsVerified) {
      _show("Please verify location first", isError: true);
      return;
    }

    if (_selfie == null) {
      _show("You must take a selfie", isError: true);
      return;
    }

    setState(() => _isLoading = true);

    try {
      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        throw "Session expired. Please login again.";
      }

      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      if (!userDoc.exists) throw "User profile not found.";

      final userData = userDoc.data()!;

      final classDoc = await FirebaseFirestore.instance
          .collection('classes')
          .doc(widget.classId)
          .get();

      if (!classDoc.exists) throw "Class not found.";

      final classData = classDoc.data()!;

      final deviceId = await _getDeviceId();
      final registeredDevice = userData['deviceId'];
      final deviceStatus = userData['deviceStatus'] ?? 'verified';

      // 🔴 RESTORED SECURITY CHECK
      if (deviceStatus == "pending_verification") {
        throw "Verify your device from email before continuing.";
      }

      final sessionId = classData['activeSessionId']?.toString();

      if (sessionId == null || sessionId.isEmpty) {
        throw "Session closed. Cannot mark attendance.";
      }

      // 🔴 SAFE DEVICE LOGIC
      if (registeredDevice == null) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .update({'deviceId': deviceId});
      } else if (registeredDevice != deviceId) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .update({
          'deviceStatus': 'pending_verification',
          'newDeviceId': deviceId,
        });

        await user.sendEmailVerification();

        throw "New device detected. Verification email sent to ${user.email}.";
      }

      final studentId = userData['studentId'] ?? user.uid;

      // 🔴 DUPLICATE CHECK
      final existing = await FirebaseFirestore.instance
          .collection('attendance_logs')
          .where('classId', isEqualTo: widget.classId)
          .where('sessionId', isEqualTo: sessionId)
          .where('studentId', isEqualTo: studentId)
          .get();

      if (existing.docs.isNotEmpty) {
        throw "Attendance already marked for this session";
      }

      // 🔴 SAFE STORAGE (NO OVERWRITE)
      final timestamp = DateTime.now().millisecondsSinceEpoch;

      final ref = FirebaseStorage.instance
          .ref()
          .child('attendance_selfies')
          .child('${studentId}_${sessionId}_$timestamp.jpg');

      await ref.putFile(_selfie!);
      final selfieUrl = await ref.getDownloadURL();

      // 🔴 FINAL LOG
      await FirebaseFirestore.instance.collection('attendance_logs').add({
        'classId': widget.classId,
        'sessionId': sessionId,
        'studentId': studentId,
        'studentName': userData['name'] ?? 'Unknown Student',
        'status': "present",
        'deviceId': deviceId,
        'deviceChanged': registeredDevice != deviceId,
        'timestamp': FieldValue.serverTimestamp(),
        'selfieUrl': selfieUrl,
      });

      _hasSubmitted = true;

      _show("Attendance marked successfully ✔");

      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _show(e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ================= UI =================
  Widget _buildButton({
    required VoidCallback? onPressed,
    required IconData icon,
    required String label,
    required Color color,
    bool isFullWidth = false,
  }) {
    return SizedBox(
      width: isFullWidth
          ? double.infinity
          : MediaQuery.of(context).size.width * 0.6,
      height: 50,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Mark Attendance")),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Icon(Icons.location_on,
                    size: 80, color: Colors.blueGrey),

                const SizedBox(height: 30),

                _buildButton(
                  onPressed: _verifyGPS,
                  icon:
                  _gpsVerified ? Icons.check_circle : Icons.gps_fixed,
                  label: _gpsVerified
                      ? "LOCATION VERIFIED"
                      : "VERIFY LOCATION",
                  color: _gpsVerified ? Colors.green : Colors.blue,
                ),

                const SizedBox(height: 15),

                _buildButton(
                  onPressed: _captureSelfie,
                  icon: Icons.camera_front,
                  label: _selfie != null
                      ? "SELFIE CAPTURED"
                      : "TAKE SELFIE",
                  color: Colors.blueAccent,
                ),

                const SizedBox(height: 25),

                if (_selfie != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      _selfie!,
                      height: 200,
                      width: 200,
                      fit: BoxFit.cover,
                    ),
                  ),

                const SizedBox(height: 40),

                _buildButton(
                  onPressed: (_gpsVerified &&
                      _selfie != null &&
                      !_hasSubmitted)
                      ? _submit
                      : null,
                  icon: Icons.send,
                  label: "SUBMIT ATTENDANCE",
                  color: Colors.green,
                  isFullWidth: true,
                ),
              ],
            ),
          ),

          if (_isLoading)
            Container(
              color: Colors.black26,
              child: const Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}