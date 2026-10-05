import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/workout_session_model.dart';
import '../models/exercise_block.dart';
import '../services/firebase_service.dart';
import '../utils/app_theme.dart';
import '../widgets/form_score_ring.dart';
import '../widgets/exercise_timeline_card.dart';

class SessionDetailScreen extends StatefulWidget {
  final SessionModel session;
  final List<ExerciseBlock>? initialBlocks;

  const SessionDetailScreen({
    Key? key,
    required this.session,
    this.initialBlocks,
  }) : super(key: key);

  @override
  State<SessionDetailScreen> createState() => _SessionDetailScreenState();
}

class _SessionDetailScreenState extends State<SessionDetailScreen> {
  final FirebaseService _firebaseService = FirebaseService();
  List<ExerciseBlock>? _exerciseBlocks;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialBlocks != null && widget.initialBlocks!.isNotEmpty) {
      _exerciseBlocks = widget.initialBlocks;
    } else {
      _loadExerciseBlocks();
    }
  }

  Future<void> _loadExerciseBlocks() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final blocks = await _firebaseService.getSessionExerciseBlocks(
        widget.session.userId,
        widget.session.sessionId,
      );

      if (mounted) {
        setState(() {
          _exerciseBlocks = blocks;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        title: const Text('Session Details'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Column(
                children: [
                  FormScoreRing(score: widget.session.avgFormScore, size: 150),
                  const SizedBox(height: 24),
                  Text(
                    DateFormat('EEEE, MMM d, yyyy').format(widget.session.sessionDate),
                    style: const TextStyle(color: AppTheme.text, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    DateFormat('hh:mm a').format(widget.session.sessionDate),
                    style: const TextStyle(color: AppTheme.muted, fontSize: 16),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            const Text('Performance Summary', style: TextStyle(color: AppTheme.text, fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppTheme.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.border),
              ),
              child: Column(
                children: [
                  _buildStatRow('Duration', '${widget.session.totalDuration} seconds'),
                  const Divider(color: AppTheme.border, height: 32),
                  _buildStatRow('Total Valid Reps', '${widget.session.totalValidReps}'),
                  const Divider(color: AppTheme.border, height: 32),
                  _buildStatRow('Total Reps', '${widget.session.totalReps}'),
                  const Divider(color: AppTheme.border, height: 32),
                  _buildStatRow(
                    'Exercises',
                    widget.session.exerciseNames.isNotEmpty
                        ? widget.session.exerciseNames.join(', ')
                        : '${widget.session.exerciseCount}',
                  ),
                ],
              ),
            ),
            if (_isLoading) ...[
              const SizedBox(height: 32),
              const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: CircularProgressIndicator(color: AppTheme.blue),
                ),
              ),
            ] else if (_exerciseBlocks != null && _exerciseBlocks!.isNotEmpty) ...[
              const SizedBox(height: 32),
              const Text(
                'Exercise Breakdown',
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              ..._exerciseBlocks!.map((block) => ExerciseTimelineCard(block: block)),
            ],
            if (widget.session.trainerFeedback != null && widget.session.trainerFeedback!.isNotEmpty) ...[
              const SizedBox(height: 32),
              const Text('Trainer Feedback', style: TextStyle(color: AppTheme.text, fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppTheme.blue.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.blue.withOpacity(0.3)),
                ),
                child: Text(
                  widget.session.trainerFeedback!,
                  style: const TextStyle(color: AppTheme.text, fontSize: 16, height: 1.5),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 16)),
        const SizedBox(width: 16),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}
