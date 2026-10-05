import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../services/firebase_service.dart';
import '../models/workout_session_model.dart';
import '../utils/app_theme.dart';
import '../widgets/mini_calendar.dart';
import '../widgets/session_card.dart';
import '../services/notification_service.dart';
import 'history_screen.dart';
import 'session_detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({Key? key}) : super(key: key);

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final FirebaseService _firebaseService = FirebaseService();
  List<SessionModel> _recentSessions = [];
  bool _isLoading = true;
  int _unreadFeedbackCount = 0;

  @override
  void initState() {
    super.initState();
    _loadData();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationService().initialize(context);
    });
  }

  Future<void> _loadData() async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    if (auth.currentUser != null) {
      final sessions = await _firebaseService.getRecentSessions(auth.currentUser!.uid, limit: 365);
      
      int unread = 0;
      try {
        final prefs = await SharedPreferences.getInstance();
        final readKeys = (prefs.getStringList('read_feedback_keys') ?? []).toSet();
        final withFeedback = sessions.where((s) => s.trainerFeedback != null && s.trainerFeedback!.isNotEmpty).toList();
        unread = withFeedback.where((s) => !readKeys.contains('${s.sessionId}_${s.trainerFeedback.hashCode}')).length;
      } catch (_) {}

      if (mounted) {
        setState(() {
          _recentSessions = sessions;
          _unreadFeedbackCount = unread;
          _isLoading = false;
        });
      }
    }
  }

  List<String> _getRecommendations(String goal) {
    switch (goal) {
      case 'Weight Loss': return ['Jumping Jack', 'High Knees', 'Squat'];
      case 'Muscle Gain': return ['Squat', 'Push-Up', 'Bicep Curl'];
      case 'Endurance': return ['High Knees', 'Jumping Jack', 'Plank'];
      case 'Flexibility': return ['Lunge', 'Plank', 'Squat'];
      default: return ['Squat', 'Push-Up', 'Plank'];
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context);
    final user = auth.currentUser;
    if (user == null) return const Scaffold(backgroundColor: AppTheme.bg);

    List<DateTime> activeDates = _recentSessions.map((s) => s.sessionDate).toList();
    List<String> recs = _getRecommendations(user.fitnessGoal);

    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        title: Text('Hello, ${user.name.split(' ').first}!'),
        actions: [
          IconButton(
            icon: _unreadFeedbackCount > 0
                ? Badge.count(
                    count: _unreadFeedbackCount,
                    backgroundColor: AppTheme.blue,
                    textColor: Colors.black,
                    child: const Icon(Icons.notifications_active),
                  )
                : const Icon(Icons.notifications_active),
            onPressed: () async {
              await Navigator.pushNamed(context, AppRoutes.notifications);
              if (mounted) {
                _loadData();
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.person),
            onPressed: () => Navigator.pushNamed(context, AppRoutes.profile),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadData,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (user.pendingCoachRequest != null) ...[
                    _buildPendingInviteBanner(user, auth),
                    const SizedBox(height: 16),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: _buildStatBox('Today\'s Sessions', '${_recentSessions.where((s) => s.sessionDate.day == DateTime.now().day).length}', Icons.today, Colors.orange),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildStatBox('Total Workouts', '${_recentSessions.length}', Icons.fitness_center, Colors.blue),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildStatBox('Avg Score', _recentSessions.isNotEmpty ? '${(_recentSessions.map((s) => s.avgFormScore).reduce((a, b) => a + b) / _recentSessions.length).toInt()}' : '0', Icons.analytics, Colors.green),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  MiniCalendar(
                    activeDates: activeDates,
                    onDaySelected: (date) {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => HistoryScreen(filterDate: date),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [AppTheme.blue, AppTheme.blueDark]),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: ElevatedButton(
                      onPressed: () => Navigator.pushNamed(context, AppRoutes.workout),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        padding: const EdgeInsets.symmetric(vertical: 20),
                      ),
                      child: const Text('Start Workout', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(height: 32),
                  const Text('Recommended for You', style: TextStyle(color: AppTheme.text, fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 100,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: recs.length,
                      itemBuilder: (context, index) {
                        return Container(
                          width: 120,
                          margin: const EdgeInsets.only(right: 12),
                          decoration: BoxDecoration(
                            color: AppTheme.card,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppTheme.border),
                          ),
                          alignment: Alignment.center,
                          child: Text(recs[index], style: const TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                  GestureDetector(
                    onTap: () => Navigator.pushNamed(context, AppRoutes.bodyMeasurement),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [AppTheme.blue.withOpacity(0.15), AppTheme.green.withOpacity(0.10)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.blue.withOpacity(0.35)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppTheme.blue.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.monitor_weight_outlined, color: AppTheme.blue, size: 26),
                          ),
                          const SizedBox(width: 14),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Body Measurement & Tracking', style: TextStyle(color: AppTheme.text, fontSize: 15, fontWeight: FontWeight.bold)),
                                SizedBox(height: 3),
                                Text('Log weight, BMI & transformation progress', style: TextStyle(color: AppTheme.muted, fontSize: 12)),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right, color: AppTheme.muted),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Recent Sessions', style: TextStyle(color: AppTheme.text, fontSize: 18, fontWeight: FontWeight.bold)),
                      TextButton(
                        onPressed: () => Navigator.pushNamed(context, AppRoutes.history),
                        child: const Text('View All', style: TextStyle(color: AppTheme.blue)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_recentSessions.isEmpty)
                    const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No recent sessions', style: TextStyle(color: AppTheme.muted))))
                  else
                    ..._recentSessions.take(5).map((s) => SessionCard(
                      session: s,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => SessionDetailScreen(session: s),
                          ),
                        );
                      },
                    )).toList(),
                ],
              ),
            ),
    );
  }

  Widget _buildStatBox(String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
      decoration: BoxDecoration(
        color: AppTheme.card2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.3)),
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.05),
            blurRadius: 10,
            spreadRadius: 2,
          )
        ]
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 8),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppTheme.text, fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppTheme.muted, fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildPendingInviteBanner(dynamic user, AuthProvider auth) {
    final req = user.pendingCoachRequest as Map<String, dynamic>? ?? {};
    final coachName = req['coachName']?.toString() ?? 'Coach';
    final coachEmail = req['coachEmail']?.toString() ?? '';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.card2,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.yellow, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.mail_outline, color: AppTheme.yellow, size: 18),
              const SizedBox(width: 8),
              Text(
                'Coaching Request from $coachName',
                style: const TextStyle(color: AppTheme.yellow, fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          if (coachEmail.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(coachEmail, style: const TextStyle(color: AppTheme.muted, fontSize: 11)),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () async {
                  await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
                    'pendingCoachRequest': FieldValue.delete(),
                  });
                  await auth.reloadUser();
                },
                child: const Text('Decline', style: TextStyle(color: AppTheme.muted, fontSize: 13)),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () async {
                  await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
                    'trainerId': req['coachId'],
                    'trainerName': coachName,
                    'pendingCoachRequest': FieldValue.delete(),
                  });
                  await auth.reloadUser();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Connected with your coach!'), backgroundColor: AppTheme.green),
                    );
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.blue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                ),
                child: const Text('Accept', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
