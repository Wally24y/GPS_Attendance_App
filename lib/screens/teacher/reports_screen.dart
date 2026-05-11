import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String? selectedClassId;
  bool isOverallView = false;

  // STAGE 4 FIX: Unified Normalization
  String normId(dynamic id) {
    if (id == null) return "";
    return id.toString().trim().replaceAll('_', '/').toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFE3F2FD),
      //appBar: AppBar(title: const Text("Attendance Reports")),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('classes').snapshots(),
        builder: (context, classSnap) {
          if (!classSnap.hasData) return const Center(child: CircularProgressIndicator());

          final classes = classSnap.data!.docs;
          if (classes.isEmpty) return const Center(child: Text("No classes found"));

          // 🔥 THE FIX: Check if the selected ID exists in the current list
          // If it doesn't (or it's null), reset it to the first available class ID
          final bool idExists = classes.any((c) => c.id == selectedClassId);
          if (!idExists) {
            selectedClassId = classes.first.id;
          }

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: DropdownButtonFormField<String>(
                  value: selectedClassId, // This is now guaranteed to exist in 'items'
                  decoration: const InputDecoration(
                      labelText: "Select Class",
                      border: OutlineInputBorder()
                  ),
                  items: classes.map((c) {
                    final data = c.data() as Map<String, dynamic>;
                    return DropdownMenuItem(
                        value: c.id,
                        child: Text(data['unit'] ?? "No Name")
                    );
                  }).toList(),
                  onChanged: (val) => setState(() => selectedClassId = val),
                ),
              ),
              // ... rest of your UI (Switch, Expanded/StreamBuilder, etc.)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text("Sessions"),
                  Switch(value: isOverallView, onChanged: (v) => setState(() => isOverallView = v)),
                  const Text("Overall"),
                ],
              ),
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('attendance_logs')
                      .where('classId', isEqualTo: selectedClassId)
                      .snapshots(),
                  builder: (context, logSnap) {
                    // (Keep your existing logSnap and classSnap logic here)
                    if (!logSnap.hasData) return const Center(child: CircularProgressIndicator());
                    final logs = logSnap.data!.docs;

                    return StreamBuilder<DocumentSnapshot>(
                      stream: FirebaseFirestore.instance.collection('classes').doc(selectedClassId).snapshots(),
                      builder: (context, currentClassSnap) {
                        if (!currentClassSnap.hasData || !currentClassSnap.data!.exists) return const SizedBox();

                        final classData = currentClassSnap.data!.data() as Map<String, dynamic>;
                        final List enrolledIds = List.from(classData['approvedStudents'] ?? []);
                        final List<String> classSessions = List<String>.from(classData['sessions'] ?? []);

                        final logSessions = logs
                            .map((l) => (l.data() as Map)['sessionId']?.toString())
                            .where((s) => s != null && s!.isNotEmpty)
                            .cast<String>()
                            .toSet();

                        final allSessionIds = {...classSessions, ...logSessions};

                        if (isOverallView) {
                          return _buildOverallView(logs, enrolledIds, classSessions.length);
                        }
                        return _buildSessionView(logs, enrolledIds, allSessionIds);
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // STAGE 4 FIX: Add this helper for PDF Generation
  Future<void> _generatePdf(String title, List<Map<String, dynamic>> data) async {
    final pdf = pw.Document();
    pdf.addPage(
      pw.Page(
        build: (context) => pw.Column(
          children: [
            pw.Header(level: 0, child: pw.Text(title)),
            pw.Table.fromTextArray(
              context: context,
              data: <List<String>>[
                <String>['Student ID', 'Name', 'Status'],
                ...data.map((item) => [
                  item['studentId'].toString(),
                  item['studentName'].toString(),
                  item['status'].toString(),
                ])
              ],
            ),
          ],
        ),
      ),
    );
    await Printing.layoutPdf(onLayout: (format) => pdf.save());
  }

// FIX: Session View with Date/Day/Time
  Widget _buildSessionView(List<QueryDocumentSnapshot> logs, List enrolledIds, Set<String> allSessions) {
    // 1. Convert set to list and sort ascending so ID 1 is Lecture 1
    List<String> sessionList = allSessions.toList();
    sessionList.sort((a, b) => a.compareTo(b));

    return ListView.builder(
      itemCount: sessionList.length,
      itemBuilder: (context, index) {
        final sessionId = sessionList[index];

        // Filter logs for this session
        final sessionLogs = logs.where((l) {
          final data = l.data() as Map<String, dynamic>;
          return data['sessionId'].toString() == sessionId.toString();
        }).toList();

        // 🔥 THE FIX: Use the index to create the Lecture Label
        final String lectureLabel = "Lecture: ${index + 1}";
        final String sessionSub = "ID: $sessionId";

        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: ExpansionTile(
            // Displays "Lecture: 1", "Lecture: 2", etc.
            title: Text(lectureLabel, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Displays the Session ID
                Text(sessionSub, style: const TextStyle(color: Colors.blueGrey)),
                Text("${sessionLogs.length} / ${enrolledIds.length} Present", style: const TextStyle(fontSize: 12)),
              ],
            ),
            trailing: IconButton(
              icon: const Icon(Icons.picture_as_pdf, color: Colors.red),
              onPressed: () async {
                List<Map<String, dynamic>> pdfData = [];
                for (var id in enrolledIds) {
                  final userSnap = await FirebaseFirestore.instance
                      .collection('users')
                      .where('studentId', isEqualTo: id.toString().trim())
                      .limit(1).get();

                  String name = userSnap.docs.isNotEmpty ? userSnap.docs.first['name'] : "No Profile ($id)";
                  final isPresent = sessionLogs.any((l) => normId((l.data() as Map)['studentId']) == normId(id));

                  pdfData.add({'studentId': id, 'studentName': name, 'status': isPresent ? "Present" : "Absent"});
                }
                // PDF will now be named "Lecture: 1 Report"
                await _generatePdf("$lectureLabel Report", pdfData);
              },
            ),
            children: enrolledIds.map((id) {
              final isPresent = sessionLogs.any((l) => normId((l.data() as Map)['studentId']) == normId(id));

              return FutureBuilder<QuerySnapshot>(
                future: FirebaseFirestore.instance
                    .collection('users')
                    .where('studentId', isEqualTo: id.toString().trim())
                    .limit(1).get(),
                builder: (context, snap) {
                  // Ensure real names show in the expanded list
                  String name = (snap.hasData && snap.data!.docs.isNotEmpty)
                      ? snap.data!.docs.first['name']
                      : "No Profile Found";

                  return ListTile(
                    dense: true,
                    title: Text("$name ($id)"),
                    trailing: Text(
                      isPresent ? "Present" : "Absent",
                      style: TextStyle(
                          color: isPresent ? Colors.green : Colors.red,
                          fontWeight: FontWeight.bold
                      ),
                    ),
                  );
                },
              );
            }).toList(),
          ),
        );
      },
    );
  }

// FIX: Overall View with Correct Name Mapping and PDF Export
  Widget _buildOverallView(List<QueryDocumentSnapshot> logs, List enrolledIds, int totalSessions) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: ElevatedButton.icon(
            icon: const Icon(Icons.picture_as_pdf, color: Colors.white),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            label: const Text("Export Full Class Report"),
            onPressed: () async {
              // Show a loading indicator if the class list is long
              List<Map<String, dynamic>> fullReportData = [];

              for (var id in enrolledIds) {
                // 1. Get the name via Query
                final userSnap = await FirebaseFirestore.instance
                    .collection('users')
                    .where('studentId', isEqualTo: id.toString().trim())
                    .limit(1)
                    .get();

                String studentName = userSnap.docs.isNotEmpty
                    ? userSnap.docs.first['name']
                    : "No Profile ($id)";

                // 2. Calculate attendance
                final attended = logs.where((l) => normId((l.data() as Map)['studentId']) == normId(id)).length;
                final p = totalSessions > 0 ? (attended / totalSessions) * 100 : 0.0;

                fullReportData.add({
                  'studentId': id,
                  'studentName': studentName, // Now passing the real name to PDF
                  'status': '${p.toStringAsFixed(1)}%'
                });
              }
              await _generatePdf("Overall Class Attendance", fullReportData);
            },
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: enrolledIds.length,
            itemBuilder: (context, index) {
              final id = enrolledIds[index];
              final attendedCount = logs.where((l) => normId((l.data() as Map)['studentId']) == normId(id)).length;
              final percent = totalSessions > 0 ? (attendedCount / totalSessions) * 100 : 0.0;

              return FutureBuilder<QuerySnapshot>(
                future: FirebaseFirestore.instance
                    .collection('users')
                    .where('studentId', isEqualTo: id.toString().trim())
                    .limit(1)
                    .get(),
                builder: (context, snap) {
                  String name = "Searching...";
                  if (snap.hasData && snap.data!.docs.isNotEmpty) {
                    name = snap.data!.docs.first['name'] ?? id;
                  }

                  return ListTile(
                    leading: CircleAvatar(child: Text("${index + 1}")),
                    title: Text("$name ($id)"),
                    subtitle: Text("$attendedCount / $totalSessions sessions"),
                    trailing: IconButton(
                      icon: const Icon(Icons.picture_as_pdf, size: 20, color: Colors.grey),
                      onPressed: () => _generatePdf("Attendance: $name", [
                        {'studentId': id, 'studentName': name, 'status': '${percent.toStringAsFixed(1)}%'}
                      ]),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}