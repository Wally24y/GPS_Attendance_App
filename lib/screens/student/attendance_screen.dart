import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'mark_attendance_screen.dart';

class AttendanceScreen extends StatelessWidget {
  const AttendanceScreen({super.key});

  String _formatTime(BuildContext context, String rawTime) {
    if (rawTime.isEmpty || !rawTime.contains(":")) return rawTime;

    final parts = rawTime.split(":");
    final hour = int.tryParse(parts[0]) ?? 0;
    final minute = int.tryParse(parts[1]) ?? 0;

    final time = TimeOfDay(hour: hour, minute: minute);
    return time.format(context);
  }

  @override
  Widget build(BuildContext context) {
    final User? user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return FutureBuilder<DocumentSnapshot>(
      future: FirebaseFirestore.instance.collection('users').doc(user.uid).get(),
      builder: (context, userSnap) {
        if (!userSnap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final userData = userSnap.data!.data() as Map<String, dynamic>;
        final String course = userData['course'] ?? '';
        final String year = userData['year'] ?? '';
        final String studentId = userData['studentId'] ?? '';

        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('classes')
              .where('course', isEqualTo: course)
              .where('year', isEqualTo: year)
              .snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            return StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('join_requests')
                  .where('studentUid', isEqualTo: user.uid)
                  .snapshots(),
              builder: (context, requestSnap) {
                final requests = requestSnap.data?.docs ?? [];

                final requestedClassIds =
                requests.map((r) => r['classId']).toSet();

                final approvedClassIds = requests
                    .where((r) => r['status'] == 'approved')
                    .map((r) => r['classId'])
                    .toSet();

                final pendingRequests =
                requests.where((r) => r['status'] == 'pending').toList();

                final rejectedRequests =
                requests.where((r) => r['status'] == 'rejected').toList();

                final classes = snapshot.data!.docs;

                bool matchesId(List list, String id) {
                  final target = id.replaceAll('_', '/');
                  return list.any((item) =>
                  item.toString().replaceAll('_', '/') == target);
                }

                final liveClasses = classes.where((c) {
                  final data = c.data() as Map<String, dynamic>;
                  final List approved = data['approvedStudents'] ?? [];
                  return (data['isLive'] ?? false) &&
                      matchesId(approved, studentId);
                }).toList();

                final availableClasses = classes.where((c) {
                  final data = c.data() as Map<String, dynamic>;
                  final List approved = data['approvedStudents'] ?? [];

                  return !matchesId(approved, studentId) &&
                      !requestedClassIds.contains(c.id);
                }).toList();

                final enrolledClasses = classes.where((c) {
                  final data = c.data() as Map<String, dynamic>;
                  final List approved = data['approvedStudents'] ?? [];
                  return matchesId(approved, studentId) &&
                      !(data['isLive'] ?? false);
                }).toList();

                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _sectionTitle("🔴 Live Sessions"),

                    if (liveClasses.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text("No active sessions right now"),
                      ),

                    ...liveClasses.map((c) => _buildLiveTile(context, c)),

                    const SizedBox(height: 20),

                    _sectionTitle("⏳ Pending Approval"),

                    if (pendingRequests.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text("No pending requests"),
                      ),

                    ...pendingRequests.map((req) {
                      final data = req.data() as Map<String, dynamic>;
                      return _buildStatusTileFromRequest(
                        context,
                        data,
                        "Waiting for lecturer approval",
                        Colors.orange,
                      );
                    }),

                    const SizedBox(height: 20),

                    _sectionTitle("❌ Denied Requests"),

                    if (rejectedRequests.isEmpty)
                      const SizedBox(),

                    ...rejectedRequests.map((req) {
                      final data = req.data() as Map<String, dynamic>;
                      return _buildStatusTileFromRequest(
                        context,
                        data,
                        "Request denied",
                        Colors.red,
                      );
                    }),

                    const SizedBox(height: 20),

                    _sectionTitle("🆕 Available Classes"),

                    if (availableClasses.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text("No available classes"),
                      ),

                    ...availableClasses.map(
                          (c) => _buildJoinTile(context, c, studentId),
                    ),

                    const SizedBox(height: 20),

                    _sectionTitle("📚 My Classes"),

                    if (enrolledClasses.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text("No enrolled classes"),
                      ),

                    ...enrolledClasses.map(
                          (c) => _buildEnrolledTile(context, c),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
    );
  }

  Widget _buildStatusTileFromRequest(
      BuildContext context,
      Map<String, dynamic> data,
      String status,
      Color color,
      ) {
    final String unit = data['unit'] ?? 'Unknown Unit';
    final String day = data['classDay'] ?? '';
    final String rawTime = data['classTime'] ?? '';

    final formattedTime = _formatTime(context, rawTime);

    return Card(
      child: ListTile(
        title: Text(unit),
        subtitle: Text("$status\n$day • $formattedTime",
            style: TextStyle(color: color)),
      ),
    );
  }

  Widget _buildJoinTile(
      BuildContext context,
      DocumentSnapshot doc,
      String studentId,
      ) {
    final data = doc.data() as Map<String, dynamic>;

    final String unit = data['unit'] ?? 'Unknown Unit';
    final String day = data['classDay'] ?? '';
    final String rawTime = data['classTime'] ?? '';
    final user = FirebaseAuth.instance.currentUser;

    String formatTime(String time) {
      if (!time.contains(":")) return time;
      final parts = time.split(":");
      final hour = int.tryParse(parts[0]) ?? 0;
      final minute = int.tryParse(parts[1]) ?? 0;
      return TimeOfDay(hour: hour, minute: minute).format(context);
    }

    final formattedTime = formatTime(rawTime);
    final normalizedStudentId = studentId.toString().replaceAll('_', '/');

    final List approvedStudents = List.from(data['approvedStudents'] ?? []);

    final bool isApproved = approvedStudents.any(
          (id) => id.toString().replaceAll('_', '/') == normalizedStudentId,
    );

    final bool sessionActive =
        data['isLive'] == true &&
            (data['activeSessionId'] ?? '').toString().isNotEmpty;

    // ==========================================================
    // 🟢 APPROVED FLOW → ENTER / COMPLETE (GREEN BUTTON)
    // ==========================================================
    if (isApproved) {
      final sessionId = data['activeSessionId'];

      if (sessionId == null || sessionId.toString().isEmpty) {
        return ListTile(
          title: Text(unit),
          subtitle: const Text("No active session"),
          trailing: const Icon(Icons.lock, color: Colors.grey),
        );
      }

      return StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('attendance_logs')
            .where('classId', isEqualTo: doc.id)
            .where('studentId', isEqualTo: normalizedStudentId)
            .where('sessionId', isEqualTo: sessionId)
            .snapshots(),
        builder: (context, snapshot) {
          final bool alreadyMarked =
              snapshot.hasData && snapshot.data!.docs.isNotEmpty;

          return Card(
            child: ListTile(
              title: Text(
                unit,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF2E7D32),
                ),
              ),
              subtitle: Text(
                sessionActive
                    ? "● Session is LIVE"
                    : "Waiting for lecturer...",
              ),
              trailing: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.white,
                ),
                onPressed: (!sessionActive || alreadyMarked)
                    ? null
                    : () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MarkAttendanceScreen(
                        classId: doc.id,
                      ),
                    ),
                  );
                },
                child: Text(alreadyMarked ? "Complete ✔" : "Enter"),
              ),
            ),
          );
        },
      );
    }

    // ==========================================================
    // 🔵 NOT APPROVED FLOW → JOIN (MERGED HERE)
    // ==========================================================
    bool isLoading = false;

    return StatefulBuilder(
      builder: (context, setState) {
        return Card(
          child: ListTile(
            title: Text(unit),
            subtitle: Text("Request access to join\n$day • $formattedTime"),
            trailing: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue,
                foregroundColor: Colors.white,
              ),
              onPressed: isLoading
                  ? null
                  : () async {
                setState(() => isLoading = true);

                try {
                  if (user == null) return;

                  final existing = await FirebaseFirestore.instance
                      .collection('join_requests')
                      .where('classId', isEqualTo: doc.id)
                      .where('studentUid', isEqualTo: user.uid)
                      .limit(1)
                      .get();

                  if (existing.docs.isNotEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text("Request already exists"),
                        backgroundColor: Colors.orange,
                      ),
                    );
                    return;
                  }

                  final userDoc = await FirebaseFirestore.instance
                      .collection('users')
                      .doc(user.uid)
                      .get();

                  final userData = userDoc.data() ?? {};

                  await FirebaseFirestore.instance
                      .collection('join_requests')
                      .add({
                    'classId': doc.id,
                    'studentUid': user.uid,
                    'studentName': userData['name'] ?? 'Unknown',
                    'studentId': normalizedStudentId,
                    'unit': unit,
                    'classDay': day,
                    'classTime': rawTime,
                    'status': 'pending',
                    'timestamp': FieldValue.serverTimestamp(),
                  });

                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text("Request sent ✔"),
                      backgroundColor: Colors.green,
                    ),
                  );
                } catch (e) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text("Error: $e"),
                      backgroundColor: Colors.red,
                    ),
                  );
                } finally {
                  if (context.mounted) {
                    setState(() => isLoading = false);
                  }
                }
              },
              child: isLoading
                  ? const SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
                  : const Text("Join"),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLiveTile(BuildContext context, DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;

    final String unit = data['unit'] ?? '';
    final String day = data['classDay'] ?? '';
    final formattedTime = _formatTime(context, data['classTime'] ?? '');

    // 🔥 FIX: We check if isLive is true AND if there is an active session ID.
    // We removed the strict now.isAfter/isBefore check which often causes
    // the button to be disabled due to tiny clock sync differences.
    final bool isSessionActuallyLive = data['isLive'] == true &&
        (data['activeSessionId'] ?? '').toString().isNotEmpty;

    return Card(
      color: Colors.green[50],
      shape: RoundedRectangleBorder(
        side: BorderSide(color: Colors.green.shade200, width: 1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: ListTile(
        leading: const Icon(Icons.sensors, color: Colors.redAccent),
        title: Text(unit, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text("Live session now\n$day • $formattedTime"),
        trailing: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green,
            foregroundColor: Colors.white,
          ),
          // Button is active as long as the lecturer has set the class to Live
          onPressed: isSessionActuallyLive
              ? () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => MarkAttendanceScreen(classId: doc.id),
              ),
            );
          }
              : null,
          child: const Text("Enter"),
        ),
      ),
    );
  }

  Widget _buildEnrolledTile(BuildContext context, DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;

    final formattedTime = _formatTime(context, data['classTime'] ?? '');

    return Card(
      child: ListTile(
        title: Text(data['unit']),
        subtitle: Text("${data['classDay']} • $formattedTime"),
        trailing: const Text("Enrolled",
            style: TextStyle(color: Colors.green)),
      ),
    );
  }
}