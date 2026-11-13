/// Marketing section (`/api/marketing/*`): leads, the content calendar with
/// its two-approval flow, the idea bank, monthly budget, occasions and goals.
/// Used by the marketing-only officer account and by admins.
///
/// Picker lists come as `{key, label}`; money/goal numbers as JSON numbers.
library;

num _num(dynamic v) => v is num ? v : (num.tryParse('${v ?? ''}') ?? 0);

num? _numN(dynamic v) => v == null ? null : _num(v);

int _int(dynamic v) => _num(v).toInt();

String? _str(dynamic v) =>
    (v == null || v.toString().trim().isEmpty) ? null : v.toString();

List<Map<String, dynamic>> _maps(dynamic v) => v is List
    ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
    : const [];

Map<String, dynamic>? _map(dynamic v) =>
    v is Map ? v.cast<String, dynamic>() : null;

/// `{"new": 5, ...}` — the server sends `[]` instead of `{}` when empty.
Map<String, int> _counts(dynamic v) => v is Map
    ? {for (final e in v.entries) '${e.key}': _int(e.value)}
    : const {};

// ==================== OPTIONS ====================

class MkOption {
  final String key;
  final String label;

  const MkOption(this.key, this.label);

  static List<MkOption> list(dynamic v) => [
    for (final m in _maps(v)) MkOption(_str(m['key']) ?? '', _str(m['label']) ?? ''),
  ];
}

class MkPerson {
  final int id;
  final String name;

  const MkPerson(this.id, this.name);

  static MkPerson? tryParse(dynamic v) {
    final m = _map(v);
    return m == null ? null : MkPerson(_int(m['id']), _str(m['name']) ?? '-');
  }
}

class MkIdeaType {
  final String key;
  final String label;
  final List<String> formats;

  const MkIdeaType(this.key, this.label, this.formats);
}

class MkCampaign {
  final int id;
  final String name;
  final String? source;

  const MkCampaign(this.id, this.name, this.source);
}

/// `GET /marketing/options` — every picker list, loaded once per session.
class MkOptions {
  final List<MkOption> leadStages;
  final List<MkOption> leadNoteKinds;
  final List<MkOption> sources;
  final List<MkCampaign> campaigns;
  final List<MkOption> platforms;
  final List<MkOption> formats;
  final List<MkOption> postStatuses;
  final List<MkOption> ideaSeasons;
  final List<MkIdeaType> ideaTypes;
  final List<MkOption> budgetKinds;
  final List<MkPerson> team;
  final bool canApprovePosts;
  final bool isAdmin;

  const MkOptions({
    this.leadStages = const [],
    this.leadNoteKinds = const [],
    this.sources = const [],
    this.campaigns = const [],
    this.platforms = const [],
    this.formats = const [],
    this.postStatuses = const [],
    this.ideaSeasons = const [],
    this.ideaTypes = const [],
    this.budgetKinds = const [],
    this.team = const [],
    this.canApprovePosts = false,
    this.isAdmin = false,
  });

  factory MkOptions.fromJson(Map<String, dynamic> j) => MkOptions(
    leadStages: MkOption.list(j['lead_stages']),
    leadNoteKinds: MkOption.list(j['lead_note_kinds']),
    sources: MkOption.list(j['sources']),
    campaigns: [
      for (final m in _maps(j['campaigns']))
        MkCampaign(_int(m['id']), _str(m['name']) ?? '-', _str(m['source'])),
    ],
    platforms: MkOption.list(j['platforms']),
    formats: MkOption.list(j['formats']),
    postStatuses: MkOption.list(j['post_statuses']),
    ideaSeasons: MkOption.list(j['idea_seasons']),
    ideaTypes: [
      for (final m in _maps(j['idea_types']))
        MkIdeaType(
          _str(m['key']) ?? '',
          _str(m['label']) ?? '',
          [for (final f in (m['formats'] as List? ?? const [])) '$f'],
        ),
    ],
    budgetKinds: MkOption.list(j['budget_kinds']),
    team: [for (final m in _maps(j['team'])) MkPerson(_int(m['id']), _str(m['name']) ?? '-')],
    canApprovePosts: j['can_approve_posts'] == true,
    isAdmin: j['is_admin'] == true,
  );

  /// Label for [key] in [list], falling back to the key itself.
  static String labelOf(List<MkOption> list, String? key) =>
      list.where((o) => o.key == key).firstOrNull?.label ?? (key ?? '');
}

// ==================== GOALS ====================

class MkGoal {
  final String metric;
  final String label;
  final String? hint;

  /// True for spend: lower is better, staying at/under target is "met".
  final bool ceiling;
  final num? target;
  final num actual;

  /// 0..100, null when no goal is set.
  final num? progress;
  final bool? met;

  const MkGoal({
    required this.metric,
    required this.label,
    this.hint,
    this.ceiling = false,
    this.target,
    this.actual = 0,
    this.progress,
    this.met,
  });

  factory MkGoal.fromJson(Map<String, dynamic> j) => MkGoal(
    metric: _str(j['metric']) ?? '',
    label: _str(j['label']) ?? '',
    hint: _str(j['hint']),
    ceiling: j['ceiling'] == true,
    target: _numN(j['target']),
    actual: _num(j['actual']),
    progress: _numN(j['progress']),
    met: j['met'] is bool ? j['met'] as bool : null,
  );

  bool get hasTarget => target != null && target! > 0;
}

// ==================== POSTS ====================

class MkNextStep {
  /// submit_idea | submit | publish
  final String action;
  final String status;
  final String label;

  const MkNextStep(this.action, this.status, this.label);

  static MkNextStep? tryParse(dynamic v) {
    final m = _map(v);
    if (m == null) return null;
    return MkNextStep(_str(m['action']) ?? '', _str(m['status']) ?? '', _str(m['label']) ?? '');
  }
}

class MkAsset {
  final int id;
  final String title;
  final String? mime;
  final int size;

  /// image | video | document
  final String kind;

  /// reference | deliverable
  final String purpose;

  /// Protected — needs the Bearer token (not a signed URL).
  final String url;

  const MkAsset({
    required this.id,
    required this.title,
    this.mime,
    this.size = 0,
    required this.kind,
    required this.purpose,
    required this.url,
  });

  factory MkAsset.fromJson(Map<String, dynamic> j) => MkAsset(
    id: _int(j['id']),
    title: _str(j['title']) ?? 'file',
    mime: _str(j['mime']),
    size: _int(j['size']),
    kind: _str(j['kind']) ?? 'document',
    purpose: _str(j['purpose']) ?? 'reference',
    url: _str(j['url']) ?? '',
  );

  bool get isImage => kind == 'image';
  bool get isVideo => kind == 'video';
  bool get isDeliverable => purpose == 'deliverable';

  /// File extension from the mime type, for saving/opening a document.
  String get extension {
    final m = mime ?? '';
    const known = {
      'application/pdf': 'pdf',
      'video/mp4': 'mp4',
      'video/quicktime': 'mov',
      'image/jpeg': 'jpg',
      'image/png': 'png',
      'image/webp': 'webp',
      'image/gif': 'gif',
    };
    if (known.containsKey(m)) return known[m]!;
    if (m.contains('wordprocessingml')) return 'docx';
    if (m.contains('spreadsheetml')) return 'xlsx';
    if (m.contains('presentationml')) return 'pptx';
    if (m.contains('msword')) return 'doc';
    if (m.contains('ms-excel')) return 'xls';
    if (m.contains('ms-powerpoint')) return 'ppt';
    final slash = m.lastIndexOf('/');
    return slash >= 0 ? m.substring(slash + 1) : 'bin';
  }
}

/// A calendar post. List endpoints fill only the list fields; the detail
/// (`GET /posts/{id}` and write responses) adds caption, assets etc.
class MkPost {
  final int id;
  final String title;
  final String platform;
  final String? platformLabel;
  final String format;
  final String? formatLabel;

  /// idea | idea_review | in_progress | review | ready | published
  final String status;
  final String? statusLabel;
  final String publishDate;
  final String? publishTime;
  final MkPerson? assignee;
  final bool isOverdue;

  /// Why the approver sent it back (shown in red).
  final String? reviewNote;
  final MkNextStep? nextStep;
  final bool canReview;
  final bool isIdeaApproved;
  final bool needsWorkUpload;

  // Detail-only
  final String? caption;
  final String? link;
  final String? sourceUrl;
  final List<MkAsset> assets;
  final int? reach;
  final int? engagements;
  final String? notes;
  final bool isApproved;
  final String? reviewedBy;
  final String? reviewedAt;

  const MkPost({
    required this.id,
    required this.title,
    required this.platform,
    this.platformLabel,
    required this.format,
    this.formatLabel,
    required this.status,
    this.statusLabel,
    required this.publishDate,
    this.publishTime,
    this.assignee,
    this.isOverdue = false,
    this.reviewNote,
    this.nextStep,
    this.canReview = false,
    this.isIdeaApproved = false,
    this.needsWorkUpload = false,
    this.caption,
    this.link,
    this.sourceUrl,
    this.assets = const [],
    this.reach,
    this.engagements,
    this.notes,
    this.isApproved = false,
    this.reviewedBy,
    this.reviewedAt,
  });

  factory MkPost.fromJson(Map<String, dynamic> j) => MkPost(
    id: _int(j['id']),
    title: _str(j['title']) ?? '-',
    platform: _str(j['platform']) ?? 'other',
    platformLabel: _str(j['platform_label']),
    format: _str(j['format']) ?? 'post',
    formatLabel: _str(j['format_label']),
    status: _str(j['status']) ?? 'idea',
    statusLabel: _str(j['status_label']),
    publishDate: _str(j['publish_date']) ?? '',
    publishTime: _str(j['publish_time']),
    assignee: MkPerson.tryParse(j['assignee']),
    isOverdue: j['is_overdue'] == true,
    reviewNote: _str(j['review_note']),
    nextStep: MkNextStep.tryParse(j['next_step']),
    canReview: j['can_review'] == true,
    isIdeaApproved: j['is_idea_approved'] == true,
    needsWorkUpload: j['needs_work_upload'] == true,
    caption: _str(j['caption']),
    link: _str(j['link']),
    sourceUrl: _str(j['source_url']),
    assets: [for (final m in _maps(j['assets'])) MkAsset.fromJson(m)],
    reach: (j['reach'] as num?)?.toInt(),
    engagements: (j['engagements'] as num?)?.toInt(),
    notes: _str(j['notes']),
    isApproved: j['is_approved'] == true,
    reviewedBy: _str(j['reviewed_by']),
    reviewedAt: _str(j['reviewed_at']),
  );

  List<MkAsset> get deliverables => assets.where((a) => a.isDeliverable).toList();
  List<MkAsset> get references => assets.where((a) => !a.isDeliverable).toList();

  bool get isPublished => status == 'published';
  bool get awaitingApproval => status == 'idea_review' || status == 'review';
}

class MkPostsMonth {
  final List<MkPost> posts;
  final Map<String, int> counts;
  final int overdue;
  final int awaitingReview;

  const MkPostsMonth({
    this.posts = const [],
    this.counts = const {},
    this.overdue = 0,
    this.awaitingReview = 0,
  });

  factory MkPostsMonth.fromJson(Map<String, dynamic> j) {
    final meta = _map(j['meta']) ?? const {};
    return MkPostsMonth(
      posts: [for (final m in _maps(j['data'])) MkPost.fromJson(m)],
      counts: _counts(meta['counts']),
      overdue: _int(meta['overdue']),
      awaitingReview: _int(meta['awaiting_review']),
    );
  }
}

// ==================== OCCASIONS ====================

/// One entry per day (a multi-day occasion repeats for each day).
class MkOccasion {
  final int id;
  final String title;

  /// holiday | national | religious | health | occasion
  final String kind;
  final String? kindLabel;
  final bool holiday;

  /// A Hijri date estimate (follows moon sighting).
  final bool approx;
  final bool recurring;
  final bool builtIn;
  final String? notes;
  final String date;

  const MkOccasion({
    required this.id,
    required this.title,
    required this.kind,
    this.kindLabel,
    this.holiday = false,
    this.approx = false,
    this.recurring = false,
    this.builtIn = false,
    this.notes,
    required this.date,
  });

  factory MkOccasion.fromJson(Map<String, dynamic> j) => MkOccasion(
    id: _int(j['id']),
    title: _str(j['title']) ?? '-',
    kind: _str(j['kind']) ?? 'occasion',
    kindLabel: _str(j['kind_label']),
    holiday: j['holiday'] == true,
    approx: j['approx'] == true,
    recurring: j['recurring'] == true,
    builtIn: j['built_in'] == true,
    notes: _str(j['notes']),
    date: _str(j['date']) ?? '',
  );
}

// ==================== LEADS ====================

class MkLeadNote {
  final int id;

  /// note | call | whatsapp | stage (system-written)
  final String kind;
  final String? kindLabel;
  final String body;
  final String? user;
  final String? createdAt;

  const MkLeadNote({
    required this.id,
    required this.kind,
    this.kindLabel,
    required this.body,
    this.user,
    this.createdAt,
  });

  factory MkLeadNote.fromJson(Map<String, dynamic> j) => MkLeadNote(
    id: _int(j['id']),
    kind: _str(j['kind']) ?? 'note',
    kindLabel: _str(j['kind_label']),
    body: _str(j['body']) ?? '',
    user: _str(j['user']),
    createdAt: _str(j['created_at']),
  );
}

class MkPatientRef {
  final int id;
  final String name;
  final String? phone;
  final String? fileNumber;

  const MkPatientRef({required this.id, required this.name, this.phone, this.fileNumber});

  static MkPatientRef? tryParse(dynamic v) {
    final m = _map(v);
    if (m == null) return null;
    return MkPatientRef(
      id: _int(m['id']),
      name: _str(m['name']) ?? '-',
      phone: _str(m['phone']),
      fileNumber: _str(m['file_number']),
    );
  }
}

class MkLead {
  final int id;
  final String name;
  final String? phone;
  final String? whatsappUrl;
  final String? source;
  final String? sourceLabel;
  final MkPerson? campaign;
  final String? interest;

  /// new | contacted | booked | converted | lost
  final String stage;
  final String? stageLabel;
  final String? lostReason;
  final MkPerson? assignee;
  final String? nextFollowUpAt;
  final bool isOverdue;
  final String? contactedAt;
  final MkPatientRef? patient;
  final String? createdAt;

  /// Only on `GET /leads/{id}`; newest first.
  final List<MkLeadNote> notes;

  const MkLead({
    required this.id,
    required this.name,
    this.phone,
    this.whatsappUrl,
    this.source,
    this.sourceLabel,
    this.campaign,
    this.interest,
    required this.stage,
    this.stageLabel,
    this.lostReason,
    this.assignee,
    this.nextFollowUpAt,
    this.isOverdue = false,
    this.contactedAt,
    this.patient,
    this.createdAt,
    this.notes = const [],
  });

  factory MkLead.fromJson(Map<String, dynamic> j) => MkLead(
    id: _int(j['id']),
    name: _str(j['name']) ?? '-',
    phone: _str(j['phone']),
    whatsappUrl: _str(j['whatsapp_url']),
    source: _str(j['source']),
    sourceLabel: _str(j['source_label']),
    campaign: MkPerson.tryParse(j['campaign']),
    interest: _str(j['interest']),
    stage: _str(j['stage']) ?? 'new',
    stageLabel: _str(j['stage_label']),
    lostReason: _str(j['lost_reason']),
    assignee: MkPerson.tryParse(j['assignee']),
    nextFollowUpAt: _str(j['next_follow_up_at']),
    isOverdue: j['is_overdue'] == true,
    contactedAt: _str(j['contacted_at']),
    patient: MkPatientRef.tryParse(j['patient']),
    createdAt: _str(j['created_at']),
    notes: [for (final m in _maps(j['notes'])) MkLeadNote.fromJson(m)],
  );

  bool get isOpen => stage == 'new' || stage == 'contacted' || stage == 'booked';
}

class MkLeadsPage {
  final List<MkLead> leads;
  final bool hasMore;

  /// Open stages only; a missing stage means 0.
  final Map<String, int> counts;

  const MkLeadsPage({this.leads = const [], this.hasMore = false, this.counts = const {}});

  factory MkLeadsPage.fromJson(Map<String, dynamic> j) {
    final meta = _map(j['meta']) ?? const {};
    final current = _int(meta['current_page']);
    final last = _int(meta['last_page']);
    return MkLeadsPage(
      leads: [for (final m in _maps(j['data'])) MkLead.fromJson(m)],
      hasMore: current < last,
      counts: _counts(meta['counts']),
    );
  }
}

// ==================== IDEAS ====================

class MkIdea {
  final int id;
  final String title;
  final String? body;
  final String season;
  final String? seasonLabel;
  final String format;
  final String? formatLabel;

  /// posts | stories | reels | tweets
  final String type;
  final String? typeLabel;
  final int usedCount;
  final bool builtIn;

  const MkIdea({
    required this.id,
    required this.title,
    this.body,
    required this.season,
    this.seasonLabel,
    required this.format,
    this.formatLabel,
    required this.type,
    this.typeLabel,
    this.usedCount = 0,
    this.builtIn = false,
  });

  factory MkIdea.fromJson(Map<String, dynamic> j) => MkIdea(
    id: _int(j['id']),
    title: _str(j['title']) ?? '-',
    body: _str(j['body']),
    season: _str(j['season']) ?? 'general',
    seasonLabel: _str(j['season_label']),
    format: _str(j['format']) ?? 'post',
    formatLabel: _str(j['format_label']),
    type: _str(j['type']) ?? 'posts',
    typeLabel: _str(j['type_label']),
    usedCount: _int(j['used_count']),
    builtIn: j['built_in'] == true,
  );
}

// ==================== BUDGET ====================

class MkBudgetItem {
  final int id;
  final String title;
  final String kind;
  final String? kindLabel;
  final num amount;
  final String? vendor;
  final String? plannedOn;
  final String? notes;
  final int? expenseId;
  final bool expensePosted;

  const MkBudgetItem({
    required this.id,
    required this.title,
    required this.kind,
    this.kindLabel,
    required this.amount,
    this.vendor,
    this.plannedOn,
    this.notes,
    this.expenseId,
    this.expensePosted = false,
  });

  factory MkBudgetItem.fromJson(Map<String, dynamic> j) => MkBudgetItem(
    id: _int(j['id']),
    title: _str(j['title']) ?? '-',
    kind: _str(j['kind']) ?? 'other',
    kindLabel: _str(j['kind_label']),
    amount: _num(j['amount']),
    vendor: _str(j['vendor']),
    plannedOn: _str(j['planned_on']),
    notes: _str(j['notes']),
    expenseId: (j['expense_id'] as num?)?.toInt(),
    expensePosted: j['expense_posted'] == true,
  );
}

class MkBudget {
  final int id;
  final num amount;
  final num allocated;
  final num remaining;

  /// open | submitted | returned | approved
  final String status;
  final String? statusLabel;
  final String? notes;
  final String? returnNote;
  final String? submittedBy;
  final String? submittedAt;
  final String? approvedBy;
  final String? approvedAt;
  final bool canEdit;
  final bool canSubmit;
  final bool canReturn;
  final bool canApprove;
  final List<MkBudgetItem> items;

  const MkBudget({
    required this.id,
    required this.amount,
    required this.allocated,
    required this.remaining,
    required this.status,
    this.statusLabel,
    this.notes,
    this.returnNote,
    this.submittedBy,
    this.submittedAt,
    this.approvedBy,
    this.approvedAt,
    this.canEdit = false,
    this.canSubmit = false,
    this.canReturn = false,
    this.canApprove = false,
    this.items = const [],
  });

  static MkBudget? tryParse(dynamic v) {
    final j = _map(v);
    if (j == null) return null;
    return MkBudget(
      id: _int(j['id']),
      amount: _num(j['amount']),
      allocated: _num(j['allocated']),
      remaining: _num(j['remaining']),
      status: _str(j['status']) ?? 'open',
      statusLabel: _str(j['status_label']),
      notes: _str(j['notes']),
      returnNote: _str(j['return_note']),
      submittedBy: _str(j['submitted_by']),
      submittedAt: _str(j['submitted_at']),
      approvedBy: _str(j['approved_by']),
      approvedAt: _str(j['approved_at']),
      canEdit: j['can_edit'] == true,
      canSubmit: j['can_submit'] == true,
      canReturn: j['can_return'] == true,
      canApprove: j['can_approve'] == true,
      items: [for (final m in _maps(j['items'])) MkBudgetItem.fromJson(m)],
    );
  }
}

class MkExpenseCategory {
  final int id;
  final String name;

  const MkExpenseCategory(this.id, this.name);
}

/// `data` of `GET /marketing/budget` and every budget write.
class MkBudgetState {
  final String month;
  final bool isAdmin;
  final MkBudget? budget;
  final List<MkExpenseCategory> expenseCategories;
  final int? defaultExpenseCategoryId;

  const MkBudgetState({
    required this.month,
    this.isAdmin = false,
    this.budget,
    this.expenseCategories = const [],
    this.defaultExpenseCategoryId,
  });

  factory MkBudgetState.fromJson(Map<String, dynamic> j) => MkBudgetState(
    month: _str(j['month']) ?? '',
    isAdmin: j['is_admin'] == true,
    budget: MkBudget.tryParse(j['budget']),
    expenseCategories: [
      for (final m in _maps(j['expense_categories']))
        MkExpenseCategory(_int(m['id']), _str(m['name_ar']) ?? _str(m['name']) ?? '-'),
    ],
    defaultExpenseCategoryId: (j['default_expense_category_id'] as num?)?.toInt(),
  );
}

// ==================== SUMMARY ====================

class MkSummary {
  final String month;
  final int leadsOpen;
  final int leadsOverdue;
  final int leadsMineOverdue;
  final int leadsThisMonth;
  final int postsOverdue;
  final int awaitingReview;
  final List<MkPost> upcoming;

  /// No `can_*` flags or items here — use `GET /marketing/budget` for those.
  final MkBudget? budget;
  final List<MkOccasion> upcomingOccasions;
  final List<MkGoal> goals;

  const MkSummary({
    required this.month,
    this.leadsOpen = 0,
    this.leadsOverdue = 0,
    this.leadsMineOverdue = 0,
    this.leadsThisMonth = 0,
    this.postsOverdue = 0,
    this.awaitingReview = 0,
    this.upcoming = const [],
    this.budget,
    this.upcomingOccasions = const [],
    this.goals = const [],
  });

  factory MkSummary.fromJson(Map<String, dynamic> j) {
    final leads = _map(j['leads']) ?? const {};
    final posts = _map(j['posts']) ?? const {};
    return MkSummary(
      month: _str(j['month']) ?? '',
      leadsOpen: _int(leads['open']),
      leadsOverdue: _int(leads['overdue']),
      leadsMineOverdue: _int(leads['mine_overdue']),
      leadsThisMonth: _int(leads['this_month']),
      postsOverdue: _int(posts['overdue']),
      awaitingReview: _int(posts['awaiting_review']),
      upcoming: [for (final m in _maps(posts['upcoming'])) MkPost.fromJson(m)],
      budget: MkBudget.tryParse(j['budget']),
      upcomingOccasions: [for (final m in _maps(j['upcoming_occasions'])) MkOccasion.fromJson(m)],
      goals: [for (final m in _maps(j['goals'])) MkGoal.fromJson(m)],
    );
  }
}
