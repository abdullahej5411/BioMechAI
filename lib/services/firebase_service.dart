import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/user_model.dart';
import '../models/workout_session_model.dart';
import '../models/exercise_block.dart';
import '../models/rep_record.dart';

class FirebaseService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<UserModel?> getCurrentUser() async {
    User? user = _auth.currentUser;
    if (user != null) {
      try {
        await user.reload();
        user = _auth.currentUser;
      } catch (_) {}
      
      // Block unverified accounts from auto-login
      if (user == null || !user.emailVerified) {
        return null;
      }

      UserModel? data = await getUserData(user.uid);
      if (data != null) return data;
      // Self-heal profile if Firestore document is missing
      final fallbackUser = UserModel(
        uid: user.uid,
        email: user.email ?? '',
        name: user.displayName?.isNotEmpty == true
            ? user.displayName!
            : (user.email != null && user.email!.contains('@')
                ? user.email!.split('@')[0]
                : 'Athlete'),
        heightCm: 175.0,
        weightKg: 70.0,
        age: 25,
        bmi: 22.86,
        fitnessGoal: 'General Fitness',
        role: 'user',
        createdAt: DateTime.now(),
        streakCount: 0,
      );
      try {
        await _firestore.collection('users').doc(fallbackUser.uid).set(fallbackUser.toMap());
      } catch (e) {
        print('[FirebaseService] Firestore save notice: $e');
      }
      return fallbackUser;
    }
    return null;
  }

  Future<UserModel?> login(String email, String password) async {
    try {
      UserCredential cred = await _auth.signInWithEmailAndPassword(email: email, password: password);
      final user = cred.user;
      if (user != null) {
        // Enforce email verification check
        if (!user.emailVerified) {
          await _auth.signOut();
          throw FirebaseAuthException(
            code: 'email-not-verified',
            message: 'Your email address is not verified yet. Please check your inbox or spam folder.',
          );
        }

        UserModel? userData = await getUserData(user.uid);
        if (userData != null) return userData;
        // Self-heal: Auth account existed, but Firestore document was missing/disabled
        final fallbackUser = UserModel(
          uid: user.uid,
          email: user.email ?? email,
          name: user.displayName?.isNotEmpty == true
              ? user.displayName!
              : (email.contains('@') ? email.split('@')[0] : 'Athlete'),
          heightCm: 175.0,
          weightKg: 70.0,
          age: 25,
          bmi: 22.86,
          fitnessGoal: 'General Fitness',
          role: 'user',
          createdAt: DateTime.now(),
          streakCount: 0,
        );
        try {
          await _firestore.collection('users').doc(fallbackUser.uid).set(fallbackUser.toMap());
        } catch (e) {
          print('[FirebaseService] Firestore login self-heal notice: $e');
        }
        return fallbackUser;
      }
    } catch (e) {
      rethrow;
    }
    return null;
  }

  Future<UserModel?> register({
    required String email,
    required String password,
    required String name,
    required double heightCm,
    required double weightKg,
    required int age,
    required String fitnessGoal,
    required String role,
  }) async {
    try {
      UserCredential cred = await _auth.createUserWithEmailAndPassword(email: email, password: password);
      final user = cred.user;
      if (user != null) {
        double safeHeight = heightCm > 0 ? heightCm : 170.0;
        double safeWeight = weightKg > 0 ? weightKg : 70.0;
        double bmi = safeWeight / ((safeHeight / 100) * (safeHeight / 100));
        if (bmi.isInfinite || bmi.isNaN) bmi = 22.0;

        UserModel newUser = UserModel(
          uid: user.uid,
          email: email,
          name: name.isNotEmpty ? name : (email.contains('@') ? email.split('@')[0] : 'Athlete'),
          heightCm: safeHeight,
          weightKg: safeWeight,
          age: age > 0 ? age : 25,
          bmi: bmi,
          fitnessGoal: fitnessGoal,
          role: role,
          createdAt: DateTime.now(),
          streakCount: 0,
        );
        try {
          await _firestore.collection('users').doc(newUser.uid).set(newUser.toMap());
        } catch (e) {
          print('[FirebaseService] Firestore registration notice (API may be disabled): $e');
        }

        // Send Email Verification and immediately sign out
        await user.sendEmailVerification();
        await _auth.signOut();

        return newUser;
      }
    } catch (e) {
      rethrow;
    }
    return null;
  }

  Future<void> resendVerificationEmail(String email, String password) async {
    try {
      UserCredential cred = await _auth.signInWithEmailAndPassword(email: email, password: password);
      final user = cred.user;
      if (user != null) {
        await user.sendEmailVerification();
        await _auth.signOut();
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<void> logout() async {
    await _auth.signOut();
  }

  Future<void> resetPassword(String email) async {
    await _auth.sendPasswordResetEmail(email: email);
  }

  Future<UserModel?> getUserData(String uid) async {
    try {
      DocumentSnapshot doc = await _firestore.collection('users').doc(uid).get();
      if (doc.exists && doc.data() != null) {
        return UserModel.fromMap(doc.data() as Map<String, dynamic>, doc.id);
      }
    } catch (e) {
      print('Error getting user data: $e');
    }
    return null;
  }

  Future<void> updateLastActive(String uid) async {
    await _firestore.collection('users').doc(uid).update({
      'lastActiveDate': FieldValue.serverTimestamp(),
    });
  }

  Future<void> saveWorkoutSessionAtomic({
    required SessionModel session,
    required List<ExerciseBlock> blocks,
    required List<RepRecord> reps,
  }) async {
    try {
      final batch = _firestore.batch();
      final sessionRef = _firestore
          .collection('users')
          .doc(session.userId)
          .collection('workout_sessions')
          .doc(session.sessionId);

      // 1. Master session document
      batch.set(sessionRef, session.toMap());

      // 2. Exercise blocks
      final exercisesCol = sessionRef.collection('exercises');
      for (var block in blocks) {
        final blockRef = (block.id != null && block.id!.isNotEmpty)
            ? exercisesCol.doc(block.id)
            : exercisesCol.doc();
        batch.set(blockRef, block.toMap());
      }

      // 3. Rep records
      final repsCol = sessionRef.collection('reps');
      for (var rep in reps) {
        final repRef = (rep.id != null && rep.id!.isNotEmpty)
            ? repsCol.doc(rep.id)
            : repsCol.doc();
        batch.set(repRef, rep.toMap());
      }

      // Atomic commit of all documents in a single round-trip
      await batch.commit();
    } catch (e) {
      rethrow;
    }
  }

  Future<String> saveWorkoutSession(SessionModel session) async {
    try {
      DocumentReference docRef = _firestore
          .collection('users')
          .doc(session.userId)
          .collection('workout_sessions')
          .doc(session.sessionId);
      
      await docRef.set(session.toMap());
      return docRef.id;
    } catch (e) {
      rethrow;
    }
  }

  Future<void> saveExerciseBlock(String userId, String sessionId, ExerciseBlock block) async {
    try {
      CollectionReference colRef = _firestore
          .collection('users')
          .doc(userId)
          .collection('workout_sessions')
          .doc(sessionId)
          .collection('exercises');
      
      if (block.id != null && block.id!.isNotEmpty) {
        await colRef.doc(block.id).set(block.toMap());
      } else {
        await colRef.add(block.toMap());
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<void> saveRepRecord(String userId, String sessionId, RepRecord rep) async {
    try {
      CollectionReference colRef = _firestore
          .collection('users')
          .doc(userId)
          .collection('workout_sessions')
          .doc(sessionId)
          .collection('reps');
      
      if (rep.id != null && rep.id!.isNotEmpty) {
        await colRef.doc(rep.id).set(rep.toMap());
      } else {
        await colRef.add(rep.toMap());
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<List<SessionModel>> getRecentSessions(String userId, {int limit = 5}) async {
    try {
      QuerySnapshot query = await _firestore
          .collection('users')
          .doc(userId)
          .collection('workout_sessions')
          .orderBy('sessionDate', descending: true)
          .limit(limit)
          .get();
      
      return query.docs.map((doc) => SessionModel.fromMap(doc.data() as Map<String, dynamic>, doc.id)).toList();
    } catch (e) {
      print('Error getting recent sessions: $e');
      return [];
    }
  }

  Future<List<ExerciseBlock>> getSessionExerciseBlocks(String userId, String sessionId) async {
    try {
      QuerySnapshot query = await _firestore
          .collection('users')
          .doc(userId)
          .collection('workout_sessions')
          .doc(sessionId)
          .collection('exercises')
          .get();

      List<ExerciseBlock> blocks = query.docs
          .map((doc) => ExerciseBlock.fromMap(doc.data() as Map<String, dynamic>, doc.id))
          .toList();

      blocks.sort((a, b) => a.startTimestamp.compareTo(b.startTimestamp));
      return blocks;
    } catch (e) {
      print('Error getting session exercise blocks: $e');
      return [];
    }
  }
}
