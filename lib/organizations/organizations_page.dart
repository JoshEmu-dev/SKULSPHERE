import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../accounts/account_service.dart';
import '../auth/auth_service.dart';
import '../auth/user_role.dart';

enum OrganizationStatus { active, pending, suspended }

enum IssueSeverity { low, medium, high }

enum IssueStatus { open, inProgress, resolved }

// ---------------------------------------------------------------------------
// Models
// ---------------------------------------------------------------------------

class CampusRecord {
  final String name;
  final String country;
  final String currency;

  CampusRecord({
    required this.name,
    required this.country,
    required this.currency,
  });

  Map<String, dynamic> toMap() =>
      {'name': name, 'country': country, 'currency': currency};
}

class OrganizationRecord {
  final String id;
  final String name;
  final String administratorName;
  final String administratorEmail;
  final String country;
  final String curriculum;
  final String currency;
  final DateTime createdAt;
  final List<CampusRecord> campuses;
  final OrganizationStatus status;

  OrganizationRecord({
    required this.id,
    required this.name,
    required this.administratorName,
    required this.administratorEmail,
    required this.country,
    required this.curriculum,
    required this.currency,
    required this.campuses,
    required this.createdAt,
    this.status = OrganizationStatus.pending,
  });

  factory OrganizationRecord.fromDoc(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    final ts = d['createdAt'];
    return OrganizationRecord(
      id: doc.id,
      name: (d['name'] as String?) ?? '',
      administratorName: (d['administratorName'] as String?) ?? '',
      administratorEmail: (d['administratorEmail'] as String?) ?? '',
      country: (d['country'] as String?) ?? '',
      curriculum: (d['curriculum'] as String?) ?? '',
      currency: (d['currency'] as String?) ?? '',
      // Null for a moment while the server timestamp is still being set.
      createdAt: ts is Timestamp ? ts.toDate() : DateTime.now(),
      campuses: [
        for (final c in (d['campuses'] as List? ?? const []))
          CampusRecord(
            name: ((c as Map)['name'] as String?) ?? '',
            country: (c['country'] as String?) ?? '',
            currency: (c['currency'] as String?) ?? '',
          ),
      ],
      status: OrganizationStatus.values.firstWhere(
            (s) => s.name == d['status'],
        orElse: () => OrganizationStatus.pending,
      ),
    );
  }

  Map<String, dynamic> toMap() => {
    'name': name,
    'administratorName': administratorName,
    'administratorEmail': administratorEmail,
    'country': country,
    'curriculum': curriculum,
    'currency': currency,
    'campuses': campuses.map((c) => c.toMap()).toList(),
  };
}

/// A problem raised against a school. Stored in the top-level `issues`
/// collection with an `organizationId` so the platform controller can see
/// every school's problems in one place.
class IssueRecord {
  final String id;
  final String organizationId;
  final String title;
  final String description;
  final IssueSeverity severity;
  final IssueStatus status;
  final DateTime createdAt;
  final String resolutionNote;

  IssueRecord({
    required this.id,
    required this.organizationId,
    required this.title,
    required this.description,
    required this.severity,
    required this.status,
    required this.createdAt,
    required this.resolutionNote,
  });

  bool get isOpen => status != IssueStatus.resolved;

  factory IssueRecord.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    final ts = d['createdAt'];
    return IssueRecord(
      id: doc.id,
      organizationId: (d['organizationId'] as String?) ?? '',
      title: (d['title'] as String?) ?? '',
      description: (d['description'] as String?) ?? '',
      severity: IssueSeverity.values.firstWhere(
            (s) => s.name == d['severity'],
        orElse: () => IssueSeverity.medium,
      ),
      status: IssueStatus.values.firstWhere(
            (s) => s.name == d['status'],
        orElse: () => IssueStatus.open,
      ),
      createdAt: ts is Timestamp ? ts.toDate() : DateTime.now(),
      resolutionNote: (d['resolutionNote'] as String?) ?? '',
    );
  }
}

class _IssueDraft {
  final String title;
  final String description;
  final IssueSeverity severity;
  _IssueDraft(this.title, this.description, this.severity);
}

/// Everything that says "this school needs your attention": issues someone
/// logged, plus problems the page detects on its own.
class _Attention {
  final List<IssueRecord> openIssues;
  final List<String> flags;

  _Attention(this.openIssues, this.flags);

  int get total => openIssues.length + flags.length;
  bool get needsAttention => total > 0;

  /// Higher number = more urgent. Used to sort the worst schools to the top.
  int get score {
    var s = flags.length;
    for (final i in openIssues) {
      s += switch (i.severity) {
        IssueSeverity.high => 100,
        IssueSeverity.medium => 10,
        IssueSeverity.low => 1,
      };
    }
    return s;
  }

  Color get color {
    if (openIssues.any((i) => i.severity == IssueSeverity.high)) {
      return Colors.red;
    }
    if (flags.isNotEmpty ||
        openIssues.any((i) => i.severity == IssueSeverity.medium)) {
      return Colors.orange;
    }
    return const Color(0xFF1769E0);
  }
}

Color _severityColor(IssueSeverity s) => switch (s) {
  IssueSeverity.high => Colors.red,
  IssueSeverity.medium => Colors.orange,
  IssueSeverity.low => const Color(0xFF1769E0),
};

String _issueStatusLabel(IssueStatus s) => switch (s) {
  IssueStatus.open => 'Open',
  IssueStatus.inProgress => 'In progress',
  IssueStatus.resolved => 'Resolved',
};

String _timeAgo(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inDays >= 1) return '${diff.inDays}d ago';
  if (diff.inHours >= 1) return '${diff.inHours}h ago';
  if (diff.inMinutes >= 1) return '${diff.inMinutes}m ago';
  return 'just now';
}

// ---------------------------------------------------------------------------
// Page
// ---------------------------------------------------------------------------

class OrganizationsPage extends StatefulWidget {
  const OrganizationsPage({super.key});

  @override
  State<OrganizationsPage> createState() => _OrganizationsPageState();
}

class _OrganizationsPageState extends State<OrganizationsPage> {
  final _collection = FirebaseFirestore.instance.collection('organizations');
  final _issuesCollection = FirebaseFirestore.instance.collection('issues');
  final TextEditingController searchController = TextEditingController();

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _issuesSubscription;
  List<OrganizationRecord> organizations = [];
  List<IssueRecord> issues = [];
  bool _loading = true;
  bool _busy = false;
  bool _issuesUnavailable = false;
  String? _loadError;

  String searchQuery = '';
  String statusFilter = 'All';
  bool attentionOnly = false;

  /// A pending school older than this is treated as stuck.
  static const _stuckPendingDays = 7;

  @override
  void initState() {
    super.initState();
    _subscription = _collection
        .orderBy('createdAt', descending: true)
        .snapshots()
        .listen(
          (snapshot) {
        if (!mounted) return;
        setState(() {
          organizations =
              snapshot.docs.map(OrganizationRecord.fromDoc).toList();
          _loading = false;
          _loadError = null;
        });
      },
      onError: (_) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _loadError =
          'Could not load organizations. Check your connection and Firestore rules.';
        });
      },
    );

    // No orderBy here, so no extra Firestore index is needed.
    _issuesSubscription = _issuesCollection.snapshots().listen(
          (snapshot) {
        if (!mounted) return;
        setState(() {
          issues = snapshot.docs.map(IssueRecord.fromDoc).toList();
          _issuesUnavailable = false;
        });
      },
      onError: (_) {
        if (!mounted) return;
        setState(() => _issuesUnavailable = true);
      },
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _issuesSubscription?.cancel();
    searchController.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Attention logic
  // -------------------------------------------------------------------------

  List<String> _flagsFor(OrganizationRecord org) {
    final flags = <String>[];
    if (org.status == OrganizationStatus.suspended) {
      flags.add('Organization is suspended');
    }
    if (org.status == OrganizationStatus.pending) {
      final days = DateTime.now().difference(org.createdAt).inDays;
      if (days >= _stuckPendingDays) {
        flags.add('Still pending after $days days. The admin may not have set up access.');
      }
    }
    if (org.campuses.isEmpty) flags.add('No campus registered');
    return flags;
  }

  _Attention _attentionFor(OrganizationRecord org) {
    final open = issues
        .where((i) => i.organizationId == org.id && i.isOpen)
        .toList();
    return _Attention(open, _flagsFor(org));
  }

  List<OrganizationRecord> get filteredOrganizations {
    final query = searchQuery.toLowerCase();

    final list = organizations.where((organization) {
      final matchesSearch = organization.name.toLowerCase().contains(query) ||
          organization.country.toLowerCase().contains(query) ||
          organization.administratorEmail.toLowerCase().contains(query);

      final matchesStatus = statusFilter == 'All' ||
          organization.status.name.toLowerCase() == statusFilter.toLowerCase();

      final matchesAttention =
          !attentionOnly || _attentionFor(organization).needsAttention;

      return matchesSearch && matchesStatus && matchesAttention;
    }).toList();

    // Schools with the most urgent problems come first. Dart's sort is not
    // guaranteed stable, so fall back to newest-first explicitly.
    list.sort((a, b) {
      final byScore = _attentionFor(b).score.compareTo(_attentionFor(a).score);
      return byScore != 0 ? byScore : b.createdAt.compareTo(a.createdAt);
    });
    return list;
  }

  int get activeCount => organizations
      .where((item) => item.status == OrganizationStatus.active)
      .length;

  int get pendingCount => organizations
      .where((item) => item.status == OrganizationStatus.pending)
      .length;

  int get campusCount =>
      organizations.fold(0, (sum, item) => sum + item.campuses.length);

  int get attentionCount =>
      organizations.where((o) => _attentionFor(o).needsAttention).length;

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // -------------------------------------------------------------------------
  // Firestore actions
  // -------------------------------------------------------------------------

  /// Saves the school, then creates its School Admin login and emails them a
  /// link to set their password. If the login can't be created the school is
  /// removed again, so you never end up with a school nobody can sign in to.
  Future<void> _registerOrganization(OrganizationRecord draft) async {
    setState(() => _busy = true);
    final ref = _collection.doc();

    try {
      await ref.set({
        ...draft.toMap(),
        'status': OrganizationStatus.pending.name,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      _toast('Could not save the organization. Check your connection and permissions.');
      return;
    }

    try {
      final result = await AccountService.createAccount(
        email: draft.administratorEmail,
        displayName: draft.administratorName,
        role: UserRole.schoolAdmin,
        organizationId: ref.id,
      );
      _toast(result.emailSent
          ? '${draft.name} registered. A password-setup email was sent to ${draft.administratorEmail}.'
          : '${draft.name} registered, but the email could not be sent. Open the school and choose Resend admin invite.');
    } on AccountException catch (e) {
      await ref.delete();
      _toast('${e.message} Nothing was saved.');
    } catch (_) {
      await ref.delete();
      _toast('Could not create the administrator account. Nothing was saved.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> updateStatus(
      OrganizationRecord organization,
      OrganizationStatus status,
      ) async {
    try {
      await _collection.doc(organization.id).update({'status': status.name});
    } catch (_) {
      _toast('Could not update the status. Please try again.');
    }
  }

  Future<void> _resendInvite(OrganizationRecord organization) async {
    try {
      await AuthService.instance
          .sendPasswordReset(organization.administratorEmail);
      _toast('Invite sent to ${organization.administratorEmail}.');
    } catch (_) {
      _toast('Could not send the invite.');
    }
  }

  Future<void> _addIssue(OrganizationRecord org, _IssueDraft draft) async {
    try {
      await _issuesCollection.add({
        'organizationId': org.id,
        'organizationName': org.name,
        'title': draft.title,
        'description': draft.description,
        'severity': draft.severity.name,
        'status': IssueStatus.open.name,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      _toast('Could not save the issue. Please try again.');
    }
  }

  Future<void> _setIssueStatus(
      IssueRecord issue,
      IssueStatus status, {
        String note = '',
      }) async {
    try {
      await _issuesCollection.doc(issue.id).update({
        'status': status.name,
        if (status == IssueStatus.resolved) ...{
          'resolutionNote': note,
          'resolvedAt': FieldValue.serverTimestamp(),
        },
        if (status != IssueStatus.resolved) ...{
          'resolutionNote': FieldValue.delete(),
          'resolvedAt': FieldValue.delete(),
        },
      });
    } catch (_) {
      _toast('Could not update the issue. Please try again.');
    }
  }

  // -------------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.of(context).size.width;

    return SingleChildScrollView(
      padding: EdgeInsets.all(width < 600 ? 16 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_busy) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
          ],
          _buildHeader(theme),
          const SizedBox(height: 24),
          _buildStatistics(width),
          const SizedBox(height: 26),
          _buildOrganizationList(theme, width),
        ],
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 600;

        final title = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Schools & Organizations',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'Register, monitor and manage subscribing organizations.',
              style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ],
        );

        final button = FilledButton.icon(
          onPressed: _busy ? null : _showRegistrationDialog,
          icon: const Icon(Icons.add, size: 19),
          label: const Text('Register organization'),
        );

        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, const SizedBox(height: 16), button],
          );
        }

        return Row(children: [Expanded(child: title), button]);
      },
    );
  }

  Widget _buildStatistics(double width) {
    final columns = width >= 1100
        ? 5
        : width >= 650
        ? 3
        : 1;
    final attention = attentionCount;

    final stats = <_StatData>[
      _StatData('Organizations', organizations.length.toString(),
          Icons.apartment),
      _StatData('Active', activeCount.toString(), Icons.check_circle_outline),
      _StatData('Pending', pendingCount.toString(), Icons.hourglass_empty),
      _StatData('Total campuses', campusCount.toString(), Icons.location_city),
      _StatData(
        'Need attention',
        attention.toString(),
        Icons.report_problem_outlined,
        color: attention > 0 ? Colors.red : null,
        selected: attentionOnly,
        onTap: () => setState(() => attentionOnly = !attentionOnly),
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: stats.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
        childAspectRatio: width < 450 ? 3 : 2.2,
      ),
      itemBuilder: (context, index) => _OrganizationStatCard(data: stats[index]),
    );
  }

  Widget _buildOrganizationList(ThemeData theme, double width) {
    final compact = width < 750;
    final visible = filteredOrganizations;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Registered organizations',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          if (_issuesUnavailable) ...[
            const SizedBox(height: 10),
            Text(
              'Logged issues could not be loaded (check Firestore rules for the "issues" collection). Automatic checks still work.',
              style: TextStyle(fontSize: 11, color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: compact ? double.infinity : 300,
                child: TextField(
                  controller: searchController,
                  onChanged: (value) => setState(() => searchQuery = value),
                  decoration: InputDecoration(
                    hintText: 'Search organizations...',
                    prefixIcon: const Icon(Icons.search, size: 19),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: compact ? double.infinity : 170,
                child: DropdownButtonFormField<String>(
                  value: statusFilter,
                  decoration: InputDecoration(
                    labelText: 'Status',
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  items: ['All', 'Active', 'Pending', 'Suspended']
                      .map((value) =>
                      DropdownMenuItem(value: value, child: Text(value)))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) setState(() => statusFilter = value);
                  },
                ),
              ),
              FilterChip(
                avatar: const Icon(Icons.report_problem_outlined, size: 16),
                label: const Text('Needs attention'),
                selected: attentionOnly,
                onSelected: (v) => setState(() => attentionOnly = v),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 45),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_loadError != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 30),
              child: Center(
                child: Text(_loadError!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error)),
              ),
            )
          else if (visible.isEmpty)
              _buildEmptyState(theme)
            else if (compact)
                ...visible.map((organization) => _organizationCard(organization, theme))
              else
                _buildDesktopTable(theme, visible),
          if (organizations.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              '${visible.length} of ${organizations.length} organizations',
              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme) {
    final filtered =
        searchQuery.isNotEmpty || statusFilter != 'All' || attentionOnly;
    final onlyAttention = attentionOnly &&
        searchQuery.isEmpty &&
        statusFilter == 'All';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 45),
      child: Center(
        child: Column(
          children: [
            Icon(
              onlyAttention
                  ? Icons.verified_outlined
                  : Icons.apartment_outlined,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 13),
            Text(
              onlyAttention
                  ? 'No schools need attention'
                  : 'No organizations registered',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              onlyAttention
                  ? 'Every school is healthy right now.'
                  : filtered
                  ? 'Try changing your search or filter.'
                  : 'Register your first subscribing organization.',
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 15),
            if (!filtered)
              OutlinedButton.icon(
                onPressed: _busy ? null : _showRegistrationDialog,
                icon: const Icon(Icons.add),
                label: const Text('Register organization'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopTable(ThemeData theme, List<OrganizationRecord> rows) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 28,
        headingRowHeight: 45,
        dataRowMinHeight: 66,
        dataRowMaxHeight: 75,
        columns: const [
          DataColumn(label: Text('Organization')),
          DataColumn(label: Text('Country')),
          DataColumn(label: Text('Campuses')),
          DataColumn(label: Text('Curriculum')),
          DataColumn(label: Text('Status')),
          DataColumn(label: Text('Health')),
          DataColumn(label: Text('Actions')),
        ],
        rows: rows.map((organization) {
          final attention = _attentionFor(organization);
          return DataRow(
            cells: [
              DataCell(
                SizedBox(
                  width: 190,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        organization.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        organization.administratorEmail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                        const TextStyle(fontSize: 10, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                onTap: () => _showIssuesDialog(organization),
              ),
              DataCell(Text(organization.country)),
              DataCell(Text('${organization.campuses.length}')),
              DataCell(Text(organization.curriculum)),
              DataCell(_statusBadge(organization.status)),
              DataCell(
                _healthBadge(attention),
                onTap: () => _showIssuesDialog(organization),
              ),
              DataCell(
                PopupMenuButton<String>(
                  onSelected: (action) {
                    if (action == 'issues') {
                      _showIssuesDialog(organization);
                    } else if (action == 'details') {
                      _showOrganizationDetails(organization);
                    } else if (action == 'activate') {
                      updateStatus(organization, OrganizationStatus.active);
                    } else if (action == 'suspend') {
                      _confirmStatusChange(
                          organization, OrganizationStatus.suspended);
                    } else if (action == 'pending') {
                      updateStatus(organization, OrganizationStatus.pending);
                    } else if (action == 'invite') {
                      _resendInvite(organization);
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                        value: 'issues', child: Text('Manage issues')),
                    const PopupMenuItem(
                        value: 'details', child: Text('View details')),
                    const PopupMenuItem(
                        value: 'invite', child: Text('Resend admin invite')),
                    const PopupMenuDivider(),
                    if (organization.status != OrganizationStatus.active)
                      const PopupMenuItem(
                          value: 'activate',
                          child: Text('Activate organization')),
                    if (organization.status != OrganizationStatus.suspended)
                      const PopupMenuItem(
                          value: 'suspend',
                          child: Text('Suspend organization')),
                    if (organization.status != OrganizationStatus.pending)
                      const PopupMenuItem(
                          value: 'pending', child: Text('Mark as pending')),
                  ],
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }

  Widget _organizationCard(OrganizationRecord organization, ThemeData theme) {
    final attention = _attentionFor(organization);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: attention.needsAttention
          ? RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: attention.color.withValues(alpha: 0.5)),
      )
          : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.apartment_outlined, color: Color(0xFF1769E0)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    organization.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                _statusBadge(organization.status),
              ],
            ),
            const SizedBox(height: 10),
            Text(organization.administratorEmail),
            const SizedBox(height: 6),
            Text(
              '${organization.country} · ${organization.campuses.length} campuses',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                onTap: () => _showIssuesDialog(organization),
                child: _healthBadge(attention),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              children: [
                TextButton(
                  onPressed: () => _showIssuesDialog(organization),
                  child: const Text('Manage issues'),
                ),
                TextButton(
                  onPressed: () => _showOrganizationDetails(organization),
                  child: const Text('Details'),
                ),
                if (organization.status != OrganizationStatus.active)
                  TextButton(
                    onPressed: () =>
                        updateStatus(organization, OrganizationStatus.active),
                    child: const Text('Activate'),
                  ),
                if (organization.status != OrganizationStatus.suspended)
                  TextButton(
                    onPressed: () => _confirmStatusChange(
                        organization, OrganizationStatus.suspended),
                    child: const Text('Suspend'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusBadge(OrganizationStatus status) {
    final color = switch (status) {
      OrganizationStatus.active => Colors.green,
      OrganizationStatus.pending => Colors.orange,
      OrganizationStatus.suspended => Colors.red,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status.name.toUpperCase(),
        style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _healthBadge(_Attention attention) {
    if (!attention.needsAttention) {
      return const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle, size: 16, color: Colors.green),
          SizedBox(width: 5),
          Text('Healthy', style: TextStyle(fontSize: 12, color: Colors.green)),
        ],
      );
    }

    final reasons = [
      ...attention.flags,
      ...attention.openIssues.map((i) => i.title),
    ].join('\n');

    return Tooltip(
      message: reasons,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: attention.color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.report_problem_outlined,
                size: 14, color: attention.color),
            const SizedBox(width: 5),
            Text(
              attention.total == 1 ? '1 issue' : '${attention.total} issues',
              style: TextStyle(
                color: attention.color,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Dialogs
  // -------------------------------------------------------------------------

  Future<void> _showRegistrationDialog() async {
    final organization = await showDialog<OrganizationRecord>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const _RegistrationDialog(),
    );

    if (organization != null) {
      await _registerOrganization(organization);
    }
  }

  Future<void> _confirmStatusChange(
      OrganizationRecord organization,
      OrganizationStatus newStatus,
      ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Suspend organization?'),
        content: Text(
          'Suspending ${organization.name} will change its platform status. '
              'Its records will not be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm suspension'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await updateStatus(organization, newStatus);
    }
  }

  /// The working screen for one school: what is wrong, quick fixes, and the
  /// issue log. It listens to the live data, so it updates as you act.
  void _showIssuesDialog(OrganizationRecord initial) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        var showResolved = false;

        return StatefulBuilder(
          builder: (context, setDialogState) {
            return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: _collection.doc(initial.id).snapshots(),
              builder: (context, orgSnap) {
                final org = (orgSnap.hasData && orgSnap.data!.exists)
                    ? OrganizationRecord.fromDoc(orgSnap.data!)
                    : initial;
                final flags = _flagsFor(org);

                return AlertDialog(
                  title: Text(org.name),
                  content: SizedBox(
                    width: 560,
                    child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                      stream: _issuesCollection
                          .where('organizationId', isEqualTo: org.id)
                          .snapshots(),
                      builder: (context, snap) {
                        if (snap.hasError) {
                          return const Text(
                              'Could not load issues. Check Firestore rules for the "issues" collection.');
                        }
                        if (!snap.hasData) {
                          return const SizedBox(
                            height: 120,
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }

                        final all = snap.data!.docs
                            .map(IssueRecord.fromDoc)
                            .toList()
                          ..sort((a, b) {
                            if (a.isOpen != b.isOpen) return a.isOpen ? -1 : 1;
                            final bySeverity =
                            b.severity.index.compareTo(a.severity.index);
                            return bySeverity != 0
                                ? bySeverity
                                : b.createdAt.compareTo(a.createdAt);
                          });
                        final open = all.where((i) => i.isOpen).toList();
                        final resolved = all.where((i) => !i.isOpen).toList();

                        return SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  _statusBadge(org.status),
                                  Text(
                                    '${org.administratorName} · ${org.administratorEmail}',
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.grey),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              _sectionTitle('Detected problems'),
                              if (flags.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.only(top: 6),
                                  child: Text('No automatic problems found.',
                                      style: TextStyle(
                                          fontSize: 12, color: Colors.grey)),
                                )
                              else
                                ...flags.map(
                                      (f) => Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Row(
                                      crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                      children: [
                                        const Icon(Icons.warning_amber_rounded,
                                            size: 17, color: Colors.orange),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(f,
                                              style: const TextStyle(
                                                  fontSize: 12.5)),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () => _resendInvite(org),
                                    icon: const Icon(Icons.forward_to_inbox,
                                        size: 16),
                                    label: const Text('Resend admin invite'),
                                  ),
                                  if (org.status != OrganizationStatus.active)
                                    OutlinedButton.icon(
                                      onPressed: () => updateStatus(
                                          org, OrganizationStatus.active),
                                      icon: const Icon(Icons.play_arrow,
                                          size: 16),
                                      label: Text(org.status ==
                                          OrganizationStatus.suspended
                                          ? 'Reactivate'
                                          : 'Activate'),
                                    ),
                                  if (org.status !=
                                      OrganizationStatus.suspended)
                                    OutlinedButton.icon(
                                      onPressed: () => _confirmStatusChange(
                                          org, OrganizationStatus.suspended),
                                      icon: const Icon(Icons.pause, size: 16),
                                      label: const Text('Suspend'),
                                    ),
                                ],
                              ),
                              const Divider(height: 30),
                              Row(
                                children: [
                                  Expanded(
                                    child: _sectionTitle(
                                        'Logged issues (${open.length} open)'),
                                  ),
                                  FilledButton.tonalIcon(
                                    onPressed: () async {
                                      final draft =
                                      await showDialog<_IssueDraft>(
                                        context: context,
                                        builder: (_) => const _AddIssueDialog(),
                                      );
                                      if (draft != null) {
                                        await _addIssue(org, draft);
                                      }
                                    },
                                    icon: const Icon(Icons.add, size: 17),
                                    label: const Text('Log issue'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (open.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 8),
                                  child: Text('No open issues.',
                                      style: TextStyle(
                                          fontSize: 12, color: Colors.grey)),
                                ),
                              ...open.map((i) => _issueTile(context, i)),
                              if (resolved.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                TextButton.icon(
                                  onPressed: () => setDialogState(
                                          () => showResolved = !showResolved),
                                  icon: Icon(
                                      showResolved
                                          ? Icons.expand_less
                                          : Icons.expand_more,
                                      size: 18),
                                  label: Text(showResolved
                                      ? 'Hide resolved'
                                      : 'Show resolved (${resolved.length})'),
                                ),
                                if (showResolved)
                                  ...resolved.map((i) => _issueTile(context, i)),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () {
                        Navigator.pop(dialogContext);
                        _showOrganizationDetails(org);
                      },
                      child: const Text('View details'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Close'),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _sectionTitle(String text) =>
      Text(text, style: const TextStyle(fontWeight: FontWeight.bold));

  Widget _issueTile(BuildContext context, IssueRecord issue) {
    final color = _severityColor(issue.severity);
    final theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: color, width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  issue.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    decoration:
                    issue.isOpen ? null : TextDecoration.lineThrough,
                  ),
                ),
              ),
              Text(
                '${issue.severity.name} · ${_issueStatusLabel(issue.status)}',
                style: TextStyle(
                    fontSize: 11, color: color, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          if (issue.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(issue.description, style: const TextStyle(fontSize: 12)),
          ],
          if (!issue.isOpen && issue.resolutionNote.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Resolution: ${issue.resolutionNote}',
                style: const TextStyle(fontSize: 12, color: Colors.green)),
          ],
          const SizedBox(height: 4),
          Row(
            children: [
              Text(_timeAgo(issue.createdAt),
                  style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
              const Spacer(),
              if (issue.status == IssueStatus.open)
                TextButton(
                  onPressed: () =>
                      _setIssueStatus(issue, IssueStatus.inProgress),
                  child: const Text('Start working'),
                ),
              if (issue.isOpen)
                TextButton(
                  onPressed: () async {
                    final note = await showDialog<String>(
                      context: context,
                      builder: (_) => const _ResolveDialog(),
                    );
                    if (note != null) {
                      await _setIssueStatus(issue, IssueStatus.resolved,
                          note: note);
                    }
                  },
                  child: const Text('Resolve'),
                )
              else
                TextButton(
                  onPressed: () => _setIssueStatus(issue, IssueStatus.open),
                  child: const Text('Reopen'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void _showOrganizationDetails(OrganizationRecord organization) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(organization.name),
        content: SizedBox(
          width: 450,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _detail('Organization ID', organization.id),
                _detail('Administrator', organization.administratorName),
                _detail('Admin email', organization.administratorEmail),
                _detail('Country', organization.country),
                _detail('Curriculum', organization.curriculum),
                _detail('Default currency', organization.currency),
                _detail('Status', organization.status.name.toUpperCase()),
                const Divider(height: 25),
                const Text(
                  'Registered campuses',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                ...organization.campuses.map(
                      (campus) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.location_city),
                    title: Text(campus.name),
                    subtitle: Text('${campus.country} · ${campus.currency}'),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _resendInvite(organization);
            },
            child: const Text('Resend admin invite'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _showIssuesDialog(organization);
            },
            child: const Text('Manage issues'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _detail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 135,
            child: Text(
              label,
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 12))),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small widgets and dialogs
// ---------------------------------------------------------------------------

class _StatData {
  final String title;
  final String value;
  final IconData icon;
  final Color? color;
  final bool selected;
  final VoidCallback? onTap;

  _StatData(
      this.title,
      this.value,
      this.icon, {
        this.color,
        this.selected = false,
        this.onTap,
      });
}

class _OrganizationStatCard extends StatelessWidget {
  final _StatData data;

  const _OrganizationStatCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = data.color ?? theme.colorScheme.primary;

    return InkWell(
      onTap: data.onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: data.selected
                ? accent
                : theme.dividerColor.withValues(alpha: 0.15),
            width: data.selected ? 1.6 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                    child: Text(data.title, style: const TextStyle(fontSize: 12))),
                Icon(data.icon, color: accent, size: 21),
              ],
            ),
            Text(
              data.value,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.bold,
                color: data.color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddIssueDialog extends StatefulWidget {
  const _AddIssueDialog();

  @override
  State<_AddIssueDialog> createState() => _AddIssueDialogState();
}

class _AddIssueDialogState extends State<_AddIssueDialog> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  IssueSeverity _severity = IssueSeverity.medium;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Log an issue'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _title,
                decoration: const InputDecoration(
                  labelText: 'What is wrong?',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'This field is required'
                    : null,
              ),
              const SizedBox(height: 13),
              TextFormField(
                controller: _description,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Details (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 13),
              DropdownButtonFormField<IssueSeverity>(
                value: _severity,
                decoration: const InputDecoration(
                  labelText: 'Severity',
                  border: OutlineInputBorder(),
                ),
                items: IssueSeverity.values
                    .map((s) => DropdownMenuItem(
                  value: s,
                  child: Text(s.name[0].toUpperCase() +
                      s.name.substring(1)),
                ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _severity = v);
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(
              context,
              _IssueDraft(
                  _title.text.trim(), _description.text.trim(), _severity),
            );
          },
          child: const Text('Log issue'),
        ),
      ],
    );
  }
}

class _ResolveDialog extends StatefulWidget {
  const _ResolveDialog();

  @override
  State<_ResolveDialog> createState() => _ResolveDialogState();
}

class _ResolveDialogState extends State<_ResolveDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Resolve issue'),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: _note,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'What was done? (optional)',
            border: OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _note.text.trim()),
          child: const Text('Mark resolved'),
        ),
      ],
    );
  }
}

class _RegistrationDialog extends StatefulWidget {
  const _RegistrationDialog();

  @override
  State<_RegistrationDialog> createState() => _RegistrationDialogState();
}

class _RegistrationDialogState extends State<_RegistrationDialog> {
  final formKey = GlobalKey<FormState>();

  final nameController = TextEditingController();
  final adminNameController = TextEditingController();
  final emailController = TextEditingController();
  final campusController = TextEditingController();

  String country = 'Uganda';
  String curriculum = 'National / Custom';
  String currency = 'UGX';

  final countries = const [
    'Uganda', 'Kenya', 'Tanzania', 'Rwanda', 'Ghana', 'Nigeria',
    'South Africa', 'United Kingdom', 'United States', 'Other',
  ];

  final curricula = const [
    'National / Custom', 'Cambridge', 'International Baccalaureate (IB)',
    'British', 'American', 'French', 'Australian', 'Other',
  ];

  final currencies = const [
    'UGX', 'KES', 'TZS', 'RWF', 'GHS', 'NGN', 'ZAR', 'USD', 'GBP', 'EUR',
  ];

  @override
  void dispose() {
    nameController.dispose();
    adminNameController.dispose();
    emailController.dispose();
    campusController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Register organization'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _field(nameController, 'Organization / School name',
                    Icons.apartment),
                _field(adminNameController, 'Administrator full name',
                    Icons.person_outline),
                _field(emailController, 'Administrator email address',
                    Icons.email_outlined,
                    email: true),
                _field(campusController, 'Primary campus name',
                    Icons.location_city),
                const SizedBox(height: 10),
                _dropdown('Country', country, countries,
                        (value) => setState(() => country = value)),
                _dropdown('Starting curriculum', curriculum, curricula,
                        (value) => setState(() => curriculum = value)),
                _dropdown('Default currency', currency, currencies,
                        (value) => setState(() => currency = value)),
                const SizedBox(height: 8),
                const Text(
                  'The administrator will receive an email to set their own '
                      'password. The organization can add more campuses and '
                      'configure campus-specific curricula later.',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _register,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Register'),
        ),
      ],
    );
  }

  Widget _field(
      TextEditingController controller,
      String label,
      IconData icon, {
        bool email = false,
      }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: TextFormField(
        controller: controller,
        keyboardType: email ? TextInputType.emailAddress : TextInputType.text,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, size: 19),
          border: const OutlineInputBorder(),
        ),
        validator: (value) {
          if (value == null || value.trim().isEmpty) {
            return 'This field is required';
          }
          if (email &&
              !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value.trim())) {
            return 'Enter a valid email address';
          }
          return null;
        },
      ),
    );
  }

  Widget _dropdown(
      String label,
      String value,
      List<String> options,
      ValueChanged<String> onChanged,
      ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: DropdownButtonFormField<String>(
        value: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        items: options
            .map((option) => DropdownMenuItem(
          value: option,
          child: Text(option, overflow: TextOverflow.ellipsis),
        ))
            .toList(),
        onChanged: (value) {
          if (value != null) onChanged(value);
        },
      ),
    );
  }

  void _register() {
    if (!formKey.currentState!.validate()) return;

    // The real ID is assigned by Firestore when the page saves it.
    final organization = OrganizationRecord(
      id: '',
      name: nameController.text.trim(),
      administratorName: adminNameController.text.trim(),
      administratorEmail: emailController.text.trim().toLowerCase(),
      country: country,
      curriculum: curriculum,
      currency: currency,
      createdAt: DateTime.now(),
      campuses: [
        CampusRecord(
          name: campusController.text.trim(),
          country: country,
          currency: currency,
        ),
      ],
    );

    Navigator.pop(context, organization);
  }
}