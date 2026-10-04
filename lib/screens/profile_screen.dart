import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../providers/auth_provider.dart';
import '../utils/app_theme.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({Key? key}) : super(key: key);

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _isUploading = false;
  final ImagePicker _picker = ImagePicker();

  Future<void> _pickAndUploadImage(String uid) async {
    // Capture auth ref before any async gaps (BuildContext safety)
    final auth = Provider.of<AuthProvider>(context, listen: false);
    try {
      final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
      if (image == null) return;

      setState(() => _isUploading = true);

      final storageRef = FirebaseStorage.instance.ref().child('profiles/$uid');
      final uploadTask = storageRef.putFile(File(image.path));
      final snapshot = await uploadTask;
      final downloadUrl = await snapshot.ref.getDownloadURL();

      await FirebaseFirestore.instance.collection('users').doc(uid).update({
        'profilePhotoUrl': downloadUrl,
      });

      await auth.reloadUser();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile photo updated!'), backgroundColor: AppTheme.green));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to upload image: $e'), backgroundColor: AppTheme.red));
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context);
    final user = auth.currentUser;

    if (user == null) return const Scaffold(backgroundColor: AppTheme.bg);

    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(title: const Text('Profile')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            GestureDetector(
              onTap: () => _pickAndUploadImage(user.uid),
              child: Stack(
                alignment: Alignment.bottomRight,
                children: [
                  CircleAvatar(
                    radius: 50,
                    backgroundColor: AppTheme.blue,
                    backgroundImage: user.profilePhotoUrl != null ? NetworkImage(user.profilePhotoUrl!) : null,
                    child: user.profilePhotoUrl == null 
                        ? Text(user.name.isNotEmpty ? user.name[0].toUpperCase() : '?', style: const TextStyle(fontSize: 40, color: Colors.white, fontWeight: FontWeight.bold))
                        : null,
                  ),
                  if (_isUploading)
                    const Positioned.fill(child: CircularProgressIndicator(color: AppTheme.blue)),
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(color: AppTheme.card, shape: BoxShape.circle, border: Border.all(color: AppTheme.blue, width: 2)),
                    child: const Icon(Icons.edit, size: 16, color: AppTheme.blue),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(user.name, style: const TextStyle(color: AppTheme.text, fontSize: 24, fontWeight: FontWeight.bold)),
            Text(user.email, style: const TextStyle(color: AppTheme.muted, fontSize: 16)),
            const SizedBox(height: 32),
            Container(
              decoration: BoxDecoration(
                color: AppTheme.card2,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.border),
              ),
              child: Column(
                children: [
                  _buildInfoRow('Height', '${user.heightCm} cm'),
                  const Divider(color: AppTheme.border, height: 1),
                  _buildInfoRow('Weight', '${user.weightKg} kg'),
                  const Divider(color: AppTheme.border, height: 1),
                  _buildInfoRow('Age', '${user.age}'),
                  const Divider(color: AppTheme.border, height: 1),
                  _buildInfoRow('BMI', user.bmi.toStringAsFixed(1)),
                  const Divider(color: AppTheme.border, height: 1),
                  if (user.role != 'trainer') ...[
                    _buildInfoRow('Goal', user.fitnessGoal),
                    const Divider(color: AppTheme.border, height: 1),
                  ],
                  if (user.contactNumber != null && user.contactNumber!.isNotEmpty) ...[
                    _buildInfoRow('Contact', user.contactNumber!),
                    const Divider(color: AppTheme.border, height: 1),
                  ],
                  _buildInfoRow('Role', user.role.toUpperCase()),
                ],
              ),
            ),
            if (user.role != 'trainer') ...[
              const SizedBox(height: 24),
              _buildCoachingCard(user, auth),
            ],
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () async {
                  await auth.logout();
                  if (context.mounted) Navigator.pushReplacementNamed(context, AppRoutes.login);
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.red,
                  side: const BorderSide(color: AppTheme.red),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: const Text('Sign Out'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 16)),
          Flexible(child: Text(value, textAlign: TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }

  Widget _buildCoachingCard(dynamic user, AuthProvider auth) {
    if (user.pendingCoachRequest != null) {
      final req = user.pendingCoachRequest as Map<String, dynamic>;
      final coachName = req['coachName']?.toString() ?? 'Coach';
      final coachEmail = req['coachEmail']?.toString() ?? '';

      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.card2,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.yellow, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: const [
                Icon(Icons.mail_outline, color: AppTheme.yellow, size: 20),
                SizedBox(width: 8),
                Text(
                  'Coaching Request',
                  style: TextStyle(color: AppTheme.yellow, fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Coach $coachName has invited you to join their athlete roster to monitor your workout form and clinical reports.',
              style: const TextStyle(color: AppTheme.text, fontSize: 14, height: 1.3),
            ),
            if (coachEmail.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                coachEmail,
                style: const TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      try {
                        await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
                          'pendingCoachRequest': FieldValue.delete(),
                        });
                        await auth.reloadUser();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Coaching invitation declined'), backgroundColor: AppTheme.card2),
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Error: $e'), backgroundColor: AppTheme.red),
                          );
                        }
                      }
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.muted,
                      side: const BorderSide(color: AppTheme.border),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: const Text('Decline'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () async {
                      try {
                        await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
                          'trainerId': req['coachId'],
                          'trainerName': coachName,
                          'pendingCoachRequest': FieldValue.delete(),
                        });
                        await auth.reloadUser();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Connected with your coach!'), backgroundColor: AppTheme.green),
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Error: $e'), backgroundColor: AppTheme.red),
                          );
                        }
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.blue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: const Text('Accept', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (user.trainerId != null && (user.trainerId as String).isNotEmpty) {
      final coachName = user.trainerName ?? 'Coach';
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.card2,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.shield_outlined, color: AppTheme.blue, size: 20),
                const SizedBox(width: 8),
                const Text(
                  'Assigned Coach',
                  style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.green.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.green.withValues(alpha: 0.3)),
                  ),
                  child: const Text('ACTIVE', style: TextStyle(color: AppTheme.green, fontSize: 11, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Coached by $coachName',
              style: const TextStyle(color: AppTheme.text, fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
              'Your workout telemetry, form analysis, and clinical reports are synced with your coach.',
              style: TextStyle(color: AppTheme.muted, fontSize: 12, height: 1.3),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (dialogCtx) => AlertDialog(
                      backgroundColor: AppTheme.card,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppTheme.border)),
                      title: const Text('Disconnect from Coach?', style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.bold)),
                      content: Text(
                        'Are you sure you want to disconnect from $coachName? You will transition to independent training mode, and your workouts will no longer be shared with your coach.',
                        style: const TextStyle(color: AppTheme.muted, fontSize: 14),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogCtx),
                          child: const Text('Cancel', style: TextStyle(color: AppTheme.muted)),
                        ),
                        ElevatedButton(
                          onPressed: () async {
                            Navigator.pop(dialogCtx);
                            try {
                              await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
                                'trainerId': FieldValue.delete(),
                                'trainerName': FieldValue.delete(),
                              });
                              await auth.reloadUser();
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Switched to independent training mode'), backgroundColor: AppTheme.blue),
                                );
                              }
                            } catch (e) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Error: $e'), backgroundColor: AppTheme.red),
                                );
                              }
                            }
                          },
                          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.red, foregroundColor: Colors.white),
                          child: const Text('Disconnect'),
                        ),
                      ],
                    ),
                  );
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.red,
                  side: const BorderSide(color: AppTheme.red),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: const Text('Disconnect from Coach'),
              ),
            ),
          ],
        ),
      );
    }

    // Independent Athlete (Self-Guided)
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.card2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.person_outline, color: AppTheme.blue, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Independent Athlete',
                  style: TextStyle(color: AppTheme.text, fontSize: 15, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  'You are training in self-guided mode. Share your email (${user.email}) with your certified coach to receive an invitation.',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12, height: 1.3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
