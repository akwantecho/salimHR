import 'package:equatable/equatable.dart';

/// A clinic maintenance request (raised from the web panel's maintenance
/// section). Backed by `GET /api/maintenance/requests`; the admin closes one
/// with `POST /api/maintenance/requests/{id}/complete`.
class MaintenanceRequest extends Equatable {
  final int id;
  final String? requestNo;
  final String title;
  final String? description;
  final String? location;
  final String? categoryLabel;
  final String priority; // low | medium | high | urgent
  final String? priorityLabel;
  final String status; // new | in_progress | on_hold | completed | canceled
  final String? statusLabel;
  final String? reporterName;
  final String? assigneeName;
  final String? resolutionNotes;
  final DateTime createdAt;
  final DateTime? resolvedAt;

  const MaintenanceRequest({
    required this.id,
    this.requestNo,
    required this.title,
    this.description,
    this.location,
    this.categoryLabel,
    required this.priority,
    this.priorityLabel,
    required this.status,
    this.statusLabel,
    this.reporterName,
    this.assigneeName,
    this.resolutionNotes,
    required this.createdAt,
    this.resolvedAt,
  });

  factory MaintenanceRequest.fromJson(Map<String, dynamic> json) {
    String? s(dynamic v) =>
        (v == null || v.toString().trim().isEmpty) ? null : v.toString();
    return MaintenanceRequest(
      id: (json['id'] as num?)?.toInt() ?? 0,
      requestNo: s(json['request_no']),
      title: s(json['title']) ?? '-',
      description: s(json['description']),
      location: s(json['location']),
      categoryLabel: s(json['category_label']) ?? s(json['category']),
      priority: s(json['priority']) ?? 'medium',
      priorityLabel: s(json['priority_label']),
      status: s(json['status']) ?? 'new',
      statusLabel: s(json['status_label']),
      reporterName: s(json['reporter']?['name']),
      assigneeName: s(json['assignee']?['name']),
      resolutionNotes: s(json['resolution_notes']),
      createdAt: DateTime.tryParse('${json['created_at']}') ?? DateTime.now(),
      resolvedAt: DateTime.tryParse('${json['resolved_at']}'),
    );
  }

  bool get isOpen => status != 'completed' && status != 'canceled';

  bool get isUrgent => priority == 'high' || priority == 'urgent';

  @override
  List<Object?> get props => [id, status, resolvedAt];
}
