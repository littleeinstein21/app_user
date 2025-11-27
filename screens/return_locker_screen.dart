import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class ReturnLockerScreen extends StatefulWidget {
  final String userId;
  final String userName;

  const ReturnLockerScreen({
    super.key,
    required this.userId,
    required this.userName,
  });

  @override
  State<ReturnLockerScreen> createState() => _ReturnLockerScreenState();
}

class _ReturnLockerScreenState extends State<ReturnLockerScreen> {
  String? _otp;
  Timer? _timer;

  final ValueNotifier<int> _remainingTime = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _loadExistingOTP();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _remainingTime.dispose();
    super.dispose();
  }

  /// === LOAD OTP RETURN EXISTING ===
  Future<void> _loadExistingOTP() async {
    final doc = await FirebaseFirestore.instance
        .collection("return")
        .doc(widget.userId)
        .get();

    if (!doc.exists) return;

    final data = doc.data()!;
    final otp = data['otp'];
    final end = data['end'];

    if (otp == null || otp == "") return;

    final expireAt = (end as Timestamp).toDate();
    final now = DateTime.now();

    final diff = expireAt.difference(now).inSeconds;

    if (diff <= 0) {
      _invalidateOTP();
      return;
    }

    _otp = otp;
    _remainingTime.value = diff;

    _startTimer();
    setState(() {});
  }

  /// === GENERATE OTP RETURN ===
  Future<void> _generateOTP() async {
    final random = Random();
    final otp = (random.nextInt(9000) + 1000).toString();

    final now = DateTime.now();
    final expireAt = now.add(const Duration(minutes: 5));

    _otp = otp;
    _remainingTime.value = 300;

    await FirebaseFirestore.instance
        .collection("return")
        .doc(widget.userId)
        .set({
      "otp": otp,
      "start": now,
      "end": expireAt,
      "createdBy": widget.userName,
    });

    _startTimer();
    setState(() {});
  }

  /// === START TIMER ===
  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_remainingTime.value > 0) {
        _remainingTime.value--;
      } else {
        _invalidateOTP();
      }
    });
  }

  /// === DELETE OTP ===
  Future<void> _invalidateOTP() async {
    await FirebaseFirestore.instance
        .collection("return")
        .doc(widget.userId)
        .delete()
        .catchError((_) {});

    _timer?.cancel();
    _otp = null;
    _remainingTime.value = 0;

    setState(() {});
  }

  String _formatTime(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return "$m:$s";
  }

  /// ===========================================================
  ///  🔥 VERIFIKASI ISBN SEBELUM RETURN (SAMA DENGAN PICKUP)
  /// ===========================================================
  Future<void> _verifyISBNBeforeReturn(
    BuildContext context,
    String docId,
    Map<String, dynamic> data,
  ) async {
    final TextEditingController isbnC = TextEditingController();

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF2E8B82),
        title: const Text(
          "Verifikasi ISBN Buku",
          style: TextStyle(color: Colors.white),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              "Masukkan ISBN sesuai label pada buku:",
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: isbnC,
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
              final input = isbnC.text.trim();
              final correct = (data['isbn'] ?? '').toString();

              if (input == correct) {
                Navigator.pop(context);
                _returnBook(docId, data);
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

  /// === UPDATE STATUS RETURN DI FIRESTORE ===
  Future<void> _returnBook(String docId, Map<String, dynamic> data) async {
    await FirebaseFirestore.instance.collection("borrows").doc(docId).update({
      "status": "returned",
      "actionType": "RETURN",
      "updatedAt": FieldValue.serverTimestamp(),
    });

    /// Hapus OTP setelah berhasil return
    await _invalidateOTP();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("📚 Buku '${data['bookTitle']}' berhasil dikembalikan."),
        ),
      );
    }
  }

  /// ===========================================================
  ///  UI
  /// ===========================================================
  @override
  Widget build(BuildContext context) {
    final firestore = FirebaseFirestore.instance;

    return Scaffold(
      backgroundColor: const Color(0xFF035C44),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          "Pengembalian Loker",
          style: TextStyle(color: Colors.white),
        ),
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.white),
      ),

      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: firestore
                  .collection("borrows")
                  .where("userId", isEqualTo: widget.userId)
                  .where("status", isEqualTo: "picked_up")
                  .snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (snap.data!.docs.isEmpty) {
                  return const Center(
                    child: Text(
                      "Tidak ada buku yang sedang Anda pinjam.",
                      style: TextStyle(color: Colors.white70),
                    ),
                  );
                }

                final docs = snap.data!.docs;

                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final doc = docs[i];
                    final data =
                        doc.data() as Map<String, dynamic>;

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
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              "Oleh: ${data["author"]}",
                              style: const TextStyle(color: Colors.white70),
                            ),
                            const SizedBox(height: 10),

                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                ElevatedButton.icon(
                                  icon: const Icon(Icons.arrow_upward),
                                  label: const Text("Kembalikan"),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor:
                                        _otp == null ? Colors.grey : Colors.amber,
                                    foregroundColor: Colors.black,
                                  ),
                                  onPressed: _otp == null
                                      ? null
                                      : () {
                                          /// 🔥 verifikasi ISBN dulu!
                                          _verifyISBNBeforeReturn(
                                              context, doc.id, data);
                                        },
                                ),
                              ],
                            )
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),

          if (_otp != null) ...[
            const Text("Kode OTP Anda:",
                style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 8),

            Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.amber,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _otp!,
                      style: const TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.bold,
                        fontSize: 32,
                        letterSpacing: 4,
                      ),
                    ),
                  ),
            const SizedBox(height: 8),

            ValueListenableBuilder(
              valueListenable: _remainingTime,
              builder: (_, value, __) => Text(
                "OTP berlaku: ${_formatTime(value)}",
                style: const TextStyle(color: Colors.white70),
              ),
            ),

            const SizedBox(height: 15),
          ],

          ElevatedButton(
            onPressed: _otp == null ? _generateOTP : _invalidateOTP,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.amberAccent,
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 15),
            ),
            child: Text(
              _otp == null ? "Buat OTP Pengembalian" : "Hapus OTP",
              style: const TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),

          const SizedBox(height: 30),
        ],
      ),
    );
  }
}
