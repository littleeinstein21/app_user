import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class StatusProcessTimelineScreen extends StatefulWidget {
  final String userId;

  const StatusProcessTimelineScreen({super.key, required this.userId});

  @override
  State<StatusProcessTimelineScreen> createState() =>
      _StatusProcessTimelineScreenState();
}

class _StatusProcessTimelineScreenState
    extends State<StatusProcessTimelineScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  String _formatDate(Timestamp? timestamp) {
    if (timestamp == null) return "-";
    return DateFormat('dd MMM yyyy • HH:mm').format(timestamp.toDate());
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _animation =
        CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 🔹 Ubah status buku menjadi Available
  Future<void> _setBookAvailable(String bookId) async {
    try {
      final bookRef = FirebaseFirestore.instance.collection('books').doc(bookId);
      await bookRef.update({'status': 'Available'});
      debugPrint('✅ Buku $bookId berhasil diubah menjadi Available');
    } catch (e) {
      debugPrint('❌ Gagal mengubah status buku: $e');
    }
  }

  /// 🔹 Ubah status buku menjadi Borrowed
  Future<void> _setBookBorrowed(String bookId) async {
    try {
      final bookRef = FirebaseFirestore.instance.collection('books').doc(bookId);
      await bookRef.update({'status': 'Borrowed'});
      debugPrint('📘 Buku $bookId berhasil diubah menjadi Borrowed');
    } catch (e) {
      debugPrint('❌ Gagal mengubah status buku: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = FirebaseFirestore.instance
        .collection('borrows')
        .where('userId', isEqualTo: widget.userId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tracking Book Process'),
        backgroundColor: const Color(0xFF035C44),
        elevation: 0,
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: query.snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Text(
                "Terjadi kesalahan: ${snapshot.error}",
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.red),
              ),
            );
          }

          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(
              child: Text(
                'Tidak ada proses peminjaman buku.',
                style: TextStyle(fontSize: 16, color: Colors.grey),
              ),
            );
          }

          final docs = snapshot.data!.docs.toList();

          // Urutkan berdasarkan waktu
          docs.sort((a, b) {
            final aTime =
                (a['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
            final bTime =
                (b['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
            return aTime.compareTo(bTime);
          });

          final orderedTypes = [
            'BORROW_REQUEST',
            'PICKUP_READY',
            'PICKUP',
            'RETURN',
            'COLLECTED_BY_STAFF'
          ];

          // Ambil hanya proses yang valid
          final filteredDocs = docs.where((doc) {
            final data = doc.data() as Map<String, dynamic>;
            return orderedTypes.contains(data['actionType']);
          }).toList();

          final steps = orderedTypes.map((type) {
            QueryDocumentSnapshot<Object?>? match;
            try {
              match = filteredDocs.firstWhere((doc) =>
                  (doc.data() as Map<String, dynamic>)['actionType'] == type);
            } catch (_) {
              match = null;
            }
            return match;
          }).toList();

          final completedCount = steps.where((s) => s != null).length;
          _controller.forward(from: 0);

          final lastAction =
              filteredDocs.isNotEmpty ? filteredDocs.last['actionType'] : null;

          // ✅ Jika sudah dikembalikan ke staff → ubah jadi Available
          if (lastAction == 'COLLECTED_BY_STAFF') {
            final data = filteredDocs.last.data() as Map<String, dynamic>;
            final bookId = data['bookId'];
            if (bookId != null) {
              _setBookAvailable(bookId);
            }
          }

          // ✅ Jika user sudah ambil buku → ubah jadi Borrowed
          if (lastAction == 'PICKUP') {
            final data = filteredDocs.last.data() as Map<String, dynamic>;
            final bookId = data['bookId'];
            if (bookId != null) {
              _setBookBorrowed(bookId);
            }
          }

          final isCompleted = lastAction == 'COLLECTED_BY_STAFF';

          return AnimatedBuilder(
            animation: _animation,
            builder: (context, child) {
              return Column(
                children: [
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.all(20),
                      itemCount: steps.length,
                      itemBuilder: (context, index) {
                        final stepDoc = steps[index];
                        final done = stepDoc != null;
                        final actionType = orderedTypes[index];

                        IconData icon;
                        Color color;
                        String label;

                        switch (actionType) {
                          case "BORROW_REQUEST":
                            icon = Icons.library_books_outlined;
                            color = Colors.blue;
                            label = "Borrow Request";
                            break;
                          case "PICKUP_READY":
                            icon = Icons.pending_actions_outlined;
                            color = Colors.orange;
                            label = "Pickup Ready";
                            break;
                          case "PICKUP":
                            icon = Icons.shopping_bag_outlined;
                            color = Colors.teal;
                            label = "Book Picked Up";
                            break;
                          case "RETURN":
                            icon = Icons.assignment_return_outlined;
                            color = Colors.green;
                            label = "Returned";
                            break;
                          case "COLLECTED_BY_STAFF":
                            icon = Icons.person_outline;
                            color = Colors.purple;
                            label = "Collected by Staff";
                            break;
                          default:
                            icon = Icons.info_outline;
                            color = Colors.grey;
                            label = "Unknown";
                        }

                        final createdAt =
                            done ? (stepDoc['createdAt'] as Timestamp?) : null;
                        final date = _formatDate(createdAt);

                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Column(
                              children: [
                                if (index > 0)
                                  Container(
                                    width: 2,
                                    height: 40,
                                    color: index <= completedCount
                                        ? Colors.green
                                        : Colors.grey[300],
                                  ),
                                CircleAvatar(
                                  radius: 20,
                                  backgroundColor:
                                      done ? color : Colors.grey[300],
                                  child: Icon(
                                    icon,
                                    color:
                                        done ? Colors.white : Colors.grey[500],
                                    size: 20,
                                  ),
                                ),
                                if (index < steps.length - 1)
                                  Container(
                                    width: 2,
                                    height: 40,
                                    color: index < completedCount - 1
                                        ? Colors.green
                                        : Colors.grey[300],
                                  ),
                              ],
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Container(
                                margin:
                                    const EdgeInsets.only(top: 4, bottom: 12),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black12,
                                      blurRadius: 4,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      label,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                        color:
                                            done ? color : Colors.grey[600],
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      done ? date : "-",
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Colors.grey[700],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),

                  // ✅ Pesan jika sudah selesai
                  if (isCompleted)
                    Padding(
                      padding: const EdgeInsets.all(20.0),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.green[50],
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.green),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.check_circle, color: Colors.green),
                            SizedBox(width: 8),
                            Text(
                              "Proses peminjaman selesai ✅",
                              style: TextStyle(
                                fontSize: 16,
                                color: Colors.green,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
