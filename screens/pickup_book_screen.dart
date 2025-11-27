import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class PickupBookScreen extends StatefulWidget {
  final String userId;
  final String userName;

  const PickupBookScreen({
    super.key,
    required this.userId,
    required this.userName,
  });

  @override
  State<PickupBookScreen> createState() => _PickupBookScreenState();
}

class _PickupBookScreenState extends State<PickupBookScreen> {
  Timer? _localTimer;

  /// Notifier untuk menampilkan sisa detik di UI tanpa merest UI penuh
  final ValueNotifier<int> _remainingSecondsNotifier = ValueNotifier<int>(0);

  /// Notifier untuk menandakan apakah ada OTP aktif (dipakai untuk enable/disable button)
  final ValueNotifier<bool> _hasOtpNotifier = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _localTimer?.cancel();
    _remainingSecondsNotifier.dispose();
    _hasOtpNotifier.dispose();
    super.dispose();
  }

  /// Generate OTP dan tulis ke Firestore (collection 'pickup' / doc userId)
  Future<void> _generateOTPToFirestore() async {
    final otp = (Random().nextInt(9000) + 1000).toString();
    final now = DateTime.now();
    final end = now.add(const Duration(minutes: 5));

    await FirebaseFirestore.instance
        .collection('pickup')
        .doc(widget.userId)
        .set({
      'otp': otp,
      'start': Timestamp.fromDate(now),
      'end': Timestamp.fromDate(end),
      'createdBy': widget.userName,
    });
  }

  /// Hapus dokumen OTP di Firestore (dipanggil saat expired atau setelah pickup)
  Future<void> _deleteOtpInFirestore() async {
    try {
      await FirebaseFirestore.instance
          .collection('pickup')
          .doc(widget.userId)
          .delete();
    } catch (_) {}
  }

  /// Start local countdown based on Firestore end timestamp
  void _startLocalTimerFromEnd(DateTime? endTime) {
    _localTimer?.cancel();

    if (endTime == null) {
      _remainingSecondsNotifier.value = 0;
      _hasOtpNotifier.value = false;
      return;
    }

    final remaining = endTime.difference(DateTime.now()).inSeconds;
    if (remaining <= 0) {
      _deleteOtpInFirestore();
      _remainingSecondsNotifier.value = 0;
      _hasOtpNotifier.value = false;
      return;
    }

    _remainingSecondsNotifier.value = remaining;
    _hasOtpNotifier.value = true;

    _localTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      final secs = endTime.difference(DateTime.now()).inSeconds;
      if (secs <= 0) {
        await _deleteOtpInFirestore();
        _remainingSecondsNotifier.value = 0;
        _hasOtpNotifier.value = false;
        _localTimer?.cancel();
      } else {
        _remainingSecondsNotifier.value = secs;
      }
    });
  }

  /// Format MM:SS
  String _formatTime(int seconds) {
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return "$minutes:$secs";
  }

  /// Verifikasi ISBN sebelum pickup
  Future<void> _verifyISBN(
      BuildContext context, String docId, Map<String, dynamic> book) async {
    final TextEditingController isbnController = TextEditingController();

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF2E8B82),
        title: const Text(
          "Verifikasi ISBN Buku",
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              "Masukkan ISBN sesuai label:",
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: isbnController,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: "Masukkan ISBN...",
                hintStyle: const TextStyle(color: Colors.white54),
                filled: true,
                fillColor: Colors.white10,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            child: const Text("Batal", style: TextStyle(color: Colors.red)),
            onPressed: () => Navigator.pop(context),
          ),
          TextButton(
            child: const Text("Konfirmasi", style: TextStyle(color: Colors.amber)),
            onPressed: () async {
              final inputISBN = isbnController.text.trim();
              final correctISBN = (book['isbn'] ?? '').toString();

              if (inputISBN == correctISBN) {
                Navigator.pop(context);
                await _recordPickupTransaction(context, docId, book);
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    backgroundColor: Colors.red,
                    content: Text("❌ ISBN tidak cocok!"),
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  /// Catat pickup ke Firestore (borrows) dan hapus OTP
  Future<void> _recordPickupTransaction(
      BuildContext context, String docId, Map<String, dynamic> book) async {
    await FirebaseFirestore.instance.collection('borrows').doc(docId).update({
      'status': 'picked_up',
      'actionType': 'PICKUP',
      'updatedAt': FieldValue.serverTimestamp(),
    });

    await _deleteOtpInFirestore();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("📚 Buku '${book['bookTitle']}' berhasil diambil.")),
    );
  }

  /// Batalkan pickup
  Future<void> _cancelPickupTransaction(
      BuildContext context, String docId, Map<String, dynamic> book) async {
    await FirebaseFirestore.instance.collection('borrows').doc(docId).update({
      'status': 'cancelled',
      'actionType': 'CANCEL',
      'updatedAt': FieldValue.serverTimestamp(),
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("❌ Pengambilan dibatalkan.")),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pickupDocRef =
        FirebaseFirestore.instance.collection('pickup').doc(widget.userId);

    return Scaffold(
      backgroundColor: const Color(0xFF035C44),
      appBar: AppBar(
        title: const Text("Ambil Buku", style: TextStyle(color: Colors.white)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Column(
        children: [
          //------------------------------------------------------------
          // LIST BUKU SIAP PICKUP
          //------------------------------------------------------------
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('borrows')
                  .where('userId', isEqualTo: widget.userId)
                  .where('actionType', isEqualTo: 'PICKUP_READY')
                  .snapshots(),
              builder: (context, snapshot) {
                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const Center(
                    child: Text(
                      "📚 Belum ada buku yang siap diambil.",
                      style: TextStyle(color: Colors.white70),
                    ),
                  );
                }

                final docs = snapshot.data!.docs;

                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final doc = docs[i];
                    final data = doc.data() as Map<String, dynamic>;

                    return Card(
                      color: Colors.black,
                      margin: const EdgeInsets.only(bottom: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              data["bookTitle"] ?? "-",
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              "Oleh: ${data["author"] ?? '-'}",
                              style: const TextStyle(color: Colors.white70),
                            ),
                            const SizedBox(height: 8),

                            // BUTTON PICKUP
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                ValueListenableBuilder<bool>(
                                  valueListenable: _hasOtpNotifier,
                                  builder: (_, hasOtp, __) {
                                    return ElevatedButton.icon(
                                      icon: const Icon(Icons.check),
                                      label: const Text("Ambil"),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: hasOtp
                                            ? Colors.amber
                                            : Colors.grey,
                                        foregroundColor: Colors.black,
                                      ),
                                      onPressed: hasOtp
                                          ? () => _verifyISBN(context, doc.id, data)
                                          : null,
                                    );
                                  },
                                ),
                                const SizedBox(width: 10),
                                ElevatedButton.icon(
                                  icon: const Icon(Icons.close),
                                  label: const Text("Cancel"),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.redAccent,
                                  ),
                                  onPressed: () =>
                                      _cancelPickupTransaction(context, doc.id, data),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),

          //------------------------------------------------------------
          // OTP UI — realtime dari Firestore
          //------------------------------------------------------------
          StreamBuilder<DocumentSnapshot>(
            stream: pickupDocRef.snapshots(),
            builder: (context, snapshot) {
              if (!snapshot.hasData || !snapshot.data!.exists) {
                _localTimer?.cancel();
                _remainingSecondsNotifier.value = 0;
                _hasOtpNotifier.value = false;
                return const SizedBox();
              }

              final data = snapshot.data!.data() as Map<String, dynamic>? ?? {};
              final otp = (data['otp'] ?? '').toString();
              final endTs = data['end'] as Timestamp?;
              final endTime = endTs?.toDate();

              WidgetsBinding.instance.addPostFrameCallback((_) {
                _startLocalTimerFromEnd(endTime);
              });

              return Column(
                children: [
                  const Text("Kode OTP Anda:",
                      style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.amber,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      otp,
                      style: const TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.bold,
                        fontSize: 32,
                        letterSpacing: 4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ValueListenableBuilder<int>(
                    valueListenable: _remainingSecondsNotifier,
                    builder: (_, value, __) {
                      return Text(
                        "OTP berlaku: ${_formatTime(value)}",
                        style: const TextStyle(color: Colors.white70),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                ],
              );
            },
          ),

          //------------------------------------------------------------
          // BUTTON GENERATE / HAPUS OTP
          //------------------------------------------------------------
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: ValueListenableBuilder<bool>(
              valueListenable: _hasOtpNotifier,
              builder: (_, hasOtp, __) {
                return ElevatedButton(
                  onPressed: hasOtp
                      ? _deleteOtpInFirestore
                      : _generateOTPToFirestore,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amberAccent,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 14),
                  ),
                  child: Text(
                    hasOtp ? "Hapus OTP" : "Buat OTP Pengambilan",
                    style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }
}
