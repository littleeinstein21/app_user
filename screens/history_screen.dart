import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class HistoryScreen extends StatelessWidget {
  final String userId;
  final String userName;

  const HistoryScreen({
    super.key,
    required this.userId,
    required this.userName,
  });

  String _formatDate(Timestamp? timestamp) {
    if (timestamp == null) return "-";
    final date = timestamp.toDate();
    return DateFormat('dd/MM/yyyy HH:mm', 'id_ID').format(date);
  }

  Color _statusColor(String status) {
    switch (status) {
      case "returned":
        return Colors.greenAccent;
      case "COLLECTED_BY_STAFF":
        return Colors.purpleAccent;
      default:
        return Colors.grey;
    }
  }

  IconData _statusIcon(String status) {
    switch (status) {
      case "returned":
        return Icons.assignment_turned_in;
      case "COLLECTED_BY_STAFF":
        return Icons.check_circle_outline;
      default:
        return Icons.help_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF035C44),
      appBar: AppBar(
        title: const Text(
          "Riwayat Peminjaman",
          style: TextStyle(color: Colors.white),
        ),
        backgroundColor: const Color(0xFF035C44),
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('borrows')
            .where('userId', isEqualTo: userId)
            .where('actionType', whereIn: ['RETURN', 'COLLECTED_BY_STAFF'])
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: Colors.amberAccent),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Text(
                "Terjadi kesalahan: ${snapshot.error}",
                style: const TextStyle(color: Colors.white70, fontSize: 16),
              ),
            );
          }

          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(
              child: Text(
                "Belum ada buku yang selesai dikembalikan.",
                style: TextStyle(color: Colors.white70, fontSize: 16),
              ),
            );
          }

          final docs = snapshot.data!.docs;

          docs.sort((a, b) {
            final at =
                (a['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
            final bt =
                (b['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
            return bt.compareTo(at);
          });

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data() as Map<String, dynamic>;
              final bookTitle = data['bookTitle'] ?? "Judul Tidak Diketahui";
              final author = data['author'] ?? "Anonim";
              final isbn = data['isbn'] ?? "-";
              final actionType = data['actionType'] ?? "-";
              final returnDate = data['createdAt'] as Timestamp?;

              // Label
              final statusLabel =
                  actionType == 'COLLECTED_BY_STAFF'
                      ? 'Selesai'
                      : 'Dikembalikan';

              return Card(
                color: const Color.fromARGB(255, 0, 0, 0),
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ICON STATUS
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: _statusColor(actionType).withOpacity(0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          _statusIcon(actionType),
                          color: _statusColor(actionType),
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 14),

                      // DETAIL BUKU
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              bookTitle,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              "Penulis: $author",
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 13),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              "ISBN: $isbn",
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 13),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              "Selesai: ${_formatDate(returnDate)}",
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 12),
                            ),
                          ],
                        ),
                      ),

                      // STATUS LABEL
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: _statusColor(actionType).withOpacity(0.15),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              statusLabel,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: _statusColor(actionType),
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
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
    );
  }
}
