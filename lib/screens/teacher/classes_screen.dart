import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';

class ClassesScreen extends StatefulWidget {
  const ClassesScreen({super.key});

  @override
  State<ClassesScreen> createState() => _ClassesScreenState();
}

class _ClassesScreenState extends State<ClassesScreen> {
  final List<String> courseList = ["BBIT", "BCOM", "BSC IT"];
  final List<String> yearList = ["1", "2", "3", "4", "5", "6"];
  final List<String> days = [
    "Monday",
    "Tuesday",
    "Wednesday",
    "Thursday",
    "Friday"
  ];

  String? selectedCourse;
  String? selectedYear;
  String? selectedDay;
  TimeOfDay? selectedTime;
  String? loadingClassId;

  final TextEditingController unitController = TextEditingController();

  // STAGE 4 & 6 FIX: Standardized Normalization
  String normId(dynamic id) {
    if (id == null) return "";
    return id.toString().trim().replaceAll('_', '/').toUpperCase();
  }

  String _formatTime(BuildContext context, String? time) {
    if (time == null || !time.contains(":")) return "";
    final parts = time.split(":");
    final hour = int.tryParse(parts[0]) ?? 0;
    final minute = int.tryParse(parts[1]) ?? 0;
    return TimeOfDay(hour: hour, minute: minute).format(context);
  }

  Future<void> _approveStudent(
      String requestId, String classId, String studentId, bool approve) async {
    try {
      final requestRef = FirebaseFirestore.instance.collection('join_requests').doc(requestId);
      final requestSnap = await requestRef.get();

      if (!requestSnap.exists || requestSnap['status'] != 'pending') return;

      final batch = FirebaseFirestore.instance.batch();
      final classRef = FirebaseFirestore.instance.collection('classes').doc(classId);

      final normalizedId = normId(studentId);

      if (approve) {
        batch.update(requestRef, {
          'status': 'approved',
          'approvedAt': FieldValue.serverTimestamp(),
        });

        batch.update(classRef, {
          'approvedStudents': FieldValue.arrayUnion([normalizedId]),
        });
      } else {
        batch.update(requestRef, {
          'status': 'rejected',
          'rejectedAt': FieldValue.serverTimestamp(),
        });
      }

      await batch.commit();
      _showSnackBar(approve ? "Student Approved" : "Request Rejected", approve ? Colors.green : Colors.orange);
    } catch (e) {
      _showSnackBar("Error: $e", Colors.red);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const Scaffold(body: Center(child: Text("Not logged in")));

    return Scaffold(
      backgroundColor: const Color(0xFFE3F2FD),
      floatingActionButton: FloatingActionButton(
        backgroundColor: const Color(0xFF81C784),
        foregroundColor: Colors.white,
        onPressed: _showCreateClassDialog,
        child: const Icon(Icons.add),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('classes')
            .where('teacherId', isEqualTo: user.uid)
            .snapshots(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (!snap.hasData || snap.data!.docs.isEmpty) {
            return const Center(child: Text("No classes created"));
          }

          final classes = snap.data!.docs;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: classes.map((doc) {
              final data = doc.data() as Map<String, dynamic>;
              final List approved = List.from(data['approvedStudents'] ?? []);
              final bool isLive = data['isLive'] ?? false;

              return Card(
                // Visual Cue: Card turns light green when session is live
                color: isLive ? Colors.green[50] : null,
                child: ExpansionTile(
                  // Visual Cue: Adds a pulsing-style icon and a "LIVE" badge
                  leading: isLive
                      ? const Icon(Icons.sensors, color: Colors.red, size: 28)
                      : const Icon(Icons.class_outlined),
                  title: Row(
                    children: [
                      Text(data['unit'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
                      if (isLive) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.red,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            "LIVE",
                            style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ],
                  ),
                  subtitle: Text("${data['course']} • Year ${data['year']}\n${data['classDay']} • ${_formatTime(context, data['classTime'])}"),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("Approved Students: ${approved.length}", style: const TextStyle(fontWeight: FontWeight.w500)),
                          const Divider(),
                          const Text("Pending Requests:", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.orange)),

                          // --- FIXED SECTION: The Missing StreamBuilder ---
                          StreamBuilder<QuerySnapshot>(
                            stream: FirebaseFirestore.instance
                                .collection('join_requests')
                                .where('classId', isEqualTo: doc.id)
                                .where('status', isEqualTo: 'pending')
                                .snapshots(),
                            builder: (context, requestSnap) {
                              if (!requestSnap.hasData) return const SizedBox();

                              final requests = requestSnap.data!.docs;

                              if (requests.isEmpty) {
                                return const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 8.0),
                                  child: Text("No pending requests", style: TextStyle(fontSize: 12, color: Colors.grey)),
                                );
                              }

                              return Column(
                                children: requests.map((req) {
                                  final reqData = req.data() as Map<String, dynamic>;
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(reqData['studentName'] ?? 'Unknown Student'),
                                    subtitle: Text("ID: ${reqData['studentId']}"),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          icon: const Icon(Icons.check_circle, color: Colors.green),
                                          onPressed: () => _approveStudent(
                                              req.id,
                                              doc.id,
                                              reqData['studentId'],
                                              true
                                          ),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.cancel, color: Colors.red),
                                          onPressed: () => _approveStudent(
                                              req.id,
                                              doc.id,
                                              reqData['studentId'],
                                              false
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              );
                            },
                          ),
                          // --- END OF FIXED SECTION ---

                          const Divider(),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              ElevatedButton(
                                // Logic: Button turns Orange to "End", Green to "Start"
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isLive ? Colors.orange : Colors.green,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: loadingClassId == doc.id ? null : () => _toggleSession(doc),
                                child: loadingClassId == doc.id
                                    ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                    : Text(isLive ? "End Session" : "Start Session"),
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.blue,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: () => _editClass(doc),
                                child: const Text("Edit"),
                              ),
                              IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => _deleteClass(doc)),
                            ],
                          ),
                        ],
                      ),
                    )
                  ],
                ),
              );
            }).toList(),
          );
        },
      ),
    );
  }

  Future<void> _toggleSession(DocumentSnapshot doc) async {
    if (loadingClassId == doc.id) return;

    setState(() => loadingClassId = doc.id);

    try {
      final freshDoc = await doc.reference.get();
      final data = freshDoc.data() as Map<String, dynamic>;
      bool isLive = data['isLive'] ?? false;

      if (!isLive) {
        final sessionId = DateTime.now().millisecondsSinceEpoch.toString();

        Position? pos;
        try {
          pos = await _getLocation();
        } catch (e) {
          debugPrint("GPS error: $e");
        }

        await FirebaseFirestore.instance.collection('sessions').add({
          'classId': doc.id,
          'sessionId': sessionId,
          'startTime': FieldValue.serverTimestamp(),
        });

        await doc.reference.update({
          'isLive': true,
          'activeSessionId': sessionId,
          'startTime': FieldValue.serverTimestamp(),
          'startedBy': FirebaseAuth.instance.currentUser!.uid,

          if (pos != null) 'sessionLatitude': pos.latitude,
          if (pos != null) 'sessionLongitude': pos.longitude,

          'radius': 100,

          'sessions': FieldValue.arrayUnion([sessionId]),
        });

        _showSnackBar("Session Started", Colors.green);

      } else {
        await doc.reference.update({
          'isLive': false,
          'activeSessionId': null,
          'endedAt': FieldValue.serverTimestamp(),

          'sessionLatitude': FieldValue.delete(),
          'sessionLongitude': FieldValue.delete(),
        });

        _showSnackBar("Session Ended", Colors.blueGrey);
      }

    } catch (e) {
      _showSnackBar("Error: $e", Colors.red);
    }

    setState(() => loadingClassId = null);
  }

  Future<Position> _getLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw "Enable location services";
    }

    LocationPermission permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();

      if (permission == LocationPermission.denied) {
        throw "Location permission denied.";
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw "Location permission permanently denied. Enable in settings.";
    }

    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
      ),
    );
  }

  void _showCreateClassDialog() {
    String course = courseList.first;
    String year = yearList.first;
    String day = days.first;
    TimeOfDay time = TimeOfDay.now();
    unitController.clear();

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: const Text("Create Class"),
          content: SingleChildScrollView(
            child: Column(
              children: [
                TextField(controller: unitController, decoration: const InputDecoration(labelText: "Unit Code")),
                DropdownButtonFormField(value: course, items: courseList.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(), onChanged: (v) => setStateDialog(() => course = v.toString())),
                DropdownButtonFormField(value: year, items: yearList.map((y) => DropdownMenuItem(value: y, child: Text("Year $y"))).toList(), onChanged: (v) => setStateDialog(() => year = v.toString())),
                DropdownButtonFormField(value: day, items: days.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(), onChanged: (v) => setStateDialog(() => day = v.toString())),
                ListTile(
                  title: Text("Time: ${time.format(context)}"),
                  trailing: const Icon(Icons.access_time),
                  onTap: () async {
                    final picked = await showTimePicker(context: context, initialTime: time);
                    if (picked != null) setStateDialog(() => time = picked);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancel")),
            ElevatedButton(
              onPressed: () async {
                if (unitController.text.trim().isEmpty) return;
                await FirebaseFirestore.instance.collection('classes').add({
                  'teacherId': FirebaseAuth.instance.currentUser!.uid,
                  'unit': unitController.text.trim(),
                  'course': course,
                  'year': year,
                  'classDay': day,
                  'classTime': "${time.hour}:${time.minute.toString().padLeft(2, '0')}",
                  'approvedStudents': [],
                  'sessions': [],
                  'isLive': false,
                });
                Navigator.pop(context);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF81C784),
                foregroundColor: Colors.white,
              ),
              child: const Text("Create"),
            )
          ],
        ),
      ),
    );
  }

  void _editClass(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    selectedCourse = data['course'];
    selectedYear = data['year'];
    selectedDay = data['classDay'];
    unitController.text = data['unit'] ?? "";
    final timeParts = (data['classTime'] ?? "0:0").split(":");
    selectedTime = TimeOfDay(hour: int.tryParse(timeParts[0]) ?? 0, minute: int.tryParse(timeParts[1]) ?? 0);

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: const Text("Edit Class"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField(value: selectedCourse, items: courseList.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(), onChanged: (v) => setStateDialog(() => selectedCourse = v)),
                DropdownButtonFormField(value: selectedYear, items: yearList.map((y) => DropdownMenuItem(value: y, child: Text("Year $y"))).toList(), onChanged: (v) => setStateDialog(() => selectedYear = v)),
                DropdownButtonFormField(value: selectedDay, items: days.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(), onChanged: (v) => setStateDialog(() => selectedDay = v)),
                TextField(controller: unitController, decoration: const InputDecoration(labelText: "Unit Code")),
                Row(
                  children: [
                    Expanded(child: Text("Time: ${selectedTime!.format(context)}")),
                    TextButton(child: const Text("Pick Time"), onPressed: () async {
                      final picked = await showTimePicker(context: context, initialTime: selectedTime!);
                      if (picked != null) setStateDialog(() => selectedTime = picked);
                    }),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancel")),
            ElevatedButton(
              onPressed: () async {
                final unit = unitController.text.trim();
                if (unit.isEmpty) return;
                await doc.reference.update({
                  'unit': unit,
                  'course': selectedCourse,
                  'year': selectedYear,
                  'classDay': selectedDay,
                  'classTime': "${selectedTime!.hour}:${selectedTime!.minute.toString().padLeft(2, '0')}",
                });
                Navigator.pop(context);
                _showSnackBar("Class updated", Colors.green);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF81C784),
                foregroundColor: Colors.white,
              ),
              child: const Text("Save"),
            ),
          ],
        ),
      ),
    );
  }

  void _deleteClass(DocumentSnapshot doc) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Delete Class"),
        content: const Text("Are you sure?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancel")),
          ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.red), onPressed: () async {
            await doc.reference.delete();
            Navigator.pop(context);
          }, child: const Text("Delete")),
        ],
      ),
    );
  }

  void _showSnackBar(String msg, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: color));
  }
}