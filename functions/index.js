const admin = require("firebase-admin");
const {onDocumentUpdated} = require("firebase-functions/v2/firestore");
const {setGlobalOptions} = require("firebase-functions/v2");

// =========================
// INIT
// =========================
admin.initializeApp();
const db = admin.firestore();

setGlobalOptions({maxInstances: 10});


// ======================================================
// 1. APPROVAL NOTIFICATION (FCM)
// ======================================================
exports.onApproval = onDocumentUpdated(
    "classes/{classId}",
    async (event) => {
      const before = event.data.before.data();
      const after = event.data.after.data();

      if (!before || !after) return;

      const beforeList = before.approvedStudents || [];
      const afterList = after.approvedStudents || [];

      // No change
      if (beforeList.length === afterList.length) return;

      const newStudent = afterList.find(
          (id) => !beforeList.includes(id),
      );

      if (!newStudent) return;

      const userSnap = await db
          .collection("users")
          .where("studentId", "==", newStudent)
          .limit(1)
          .get();

      if (userSnap.empty) return;

      const userData = userSnap.docs[0].data();
      const token = userData.fcmToken;

      if (!token) return;

      await admin.messaging().send({
        token,
        notification: {
          title: "Approved 🎉",
          body: `You were approved for ${after.unit}`,
        },
      });

      console.log("Approval notification sent");
    },
);


// ======================================================
// 2. REPORT GENERATION + ATTENDANCE LOCKING
// ======================================================
exports.generateReport = onDocumentUpdated(
    "classes/{classId}",
    async (event) => {
      const before = event.data.before.data();
      const after = event.data.after.data();

      if (!before || !after) return;

      // Trigger ONLY when session ends
      if (before.isLive === true && after.isLive === false) {
        const classId = event.params.classId;

        console.log("Session ended. Generating report...");

        const sessionId = after.sessionId || after.currentSessionId;

        if (!sessionId) {
          console.log("No sessionId found");
          return;
        }

        // Prevent duplicate report
        const existing = await db
            .collection("reports")
            .where("sessionId", "==", sessionId)
            .limit(1)
            .get();

        if (!existing.empty) {
          console.log("Report already exists");
          return;
        }

        const classSnap = await db.collection("classes").doc(classId).get();
        const classData = classSnap.data();

        if (!classData) return;

        const approvedStudents = classData.approvedStudents || [];

        const logsSnap = await db
            .collection("attendance_logs")
            .where("classId", "==", classId)
            .where("sessionId", "==", sessionId)
            .get();

        const presentStudents = logsSnap.docs.map(
            (d) => d.data().studentId,
        );

        // Save report
        await db.collection("reports").add({
          classId,
          sessionId,
          timestamp: admin.firestore.FieldValue.serverTimestamp(),
          presentStudents,
          presentCount: presentStudents.length,
          totalExpected: approvedStudents.length,
        });

        // LOCK attendance
        await db.collection("classes").doc(classId).update({
          attendanceClosed: true,
        });

        console.log("Report generated + attendance locked");
      }
    },
);
