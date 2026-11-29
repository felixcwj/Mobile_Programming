import 'package:flutter/material.dart';

import '../../l10n/planit_l10n.dart';
import '../../services/planit_api.dart';
import 'profile_widgets.dart';

class AppointmentHistoryScreen extends StatefulWidget {
  const AppointmentHistoryScreen({super.key, this.api});

  final PlanitApi? api;

  @override
  State<AppointmentHistoryScreen> createState() => _AppointmentHistoryScreenState();
}

class _AppointmentHistoryScreenState extends State<AppointmentHistoryScreen> {
  late final PlanitApi _api = widget.api ?? PlanitApi();
  late Future<List<Map<String, dynamic>>> _history = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final response = await _api.request('GET', '/mypage/appointments');
    final now = DateTime.now();

    DateTime? dateTime(Object? value) =>
        value is String ? DateTime.tryParse(value)?.toLocal() : null;

    return (response['appointments'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((appointment) {
          final end = dateTime(appointment['ends_at']) ??
              dateTime(appointment['starts_at']);
          if (end == null || end.isAfter(now)) return false;
          if (appointment['status'] != 'left') return true;
          final leftAt = dateTime(appointment['updated_at']);
          return leftAt != null && !leftAt.isBefore(end);
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) => ProfilePageScaffold(
    title: l10n(context).planHistory,
    child: FutureBuilder<List<Map<String, dynamic>>>(
      future: _history,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l10n(context).couldNotLoadServerDataPleaseTry),
                  TextButton(
                    onPressed: () => setState(() => _history = _load()),
                    child: Text(l10n(context).tryAgain),
                  ),
                ],
              ),
            ),
          );
        }
        final appointments = snapshot.data ?? const [];
        if (appointments.isEmpty) {
          return Center(child: Text(l10n(context).noPastAppointments));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: appointments.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final appointment = appointments[index];
            final title = (appointment['title'] ?? '').toString();
            final start = DateTime.tryParse((appointment['starts_at'] ?? '').toString())?.toLocal();
            final end = DateTime.tryParse((appointment['ends_at'] ?? '').toString())?.toLocal();
            final location = (appointment['location'] ?? '').toString();
            final notes = (appointment['additional_notes'] ?? '').toString();
            final material = MaterialLocalizations.of(context);
            return ListTile(
              leading: const Icon(Icons.event_note_outlined, color: profileBlue),
              title: Text(title.isEmpty ? l10n(context).planHistory : title),
              subtitle: Text([
                if (start != null)
                  '${material.formatMediumDate(start)} · ${material.formatTimeOfDay(TimeOfDay.fromDateTime(start))}',
                if (end != null && start != null)
                  '→ ${material.formatMediumDate(end)} · ${material.formatTimeOfDay(TimeOfDay.fromDateTime(end))}',
                if (location.isNotEmpty) location,
                if (notes.isNotEmpty) notes,
              ].join('\n')),
            );
          },
        );
      },
    ),
  );
}
