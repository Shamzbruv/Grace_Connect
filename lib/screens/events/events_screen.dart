import 'package:grace_connect/tutorial/tutorial_anchor.dart';
import 'dart:async';

import 'package:grace_connect/widgets/ui/app_skeleton_list_item.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import '../../providers/user_role_provider.dart';
import '../../widgets/ui/app_scaffold.dart';
import '../../widgets/ui/app_card.dart';
import '../../widgets/ui/app_button.dart';
import '../../widgets/ui/app_text_field.dart';
import '../../widgets/ui/app_loader.dart';
import '../../widgets/ui/app_feedback.dart';
import '../../services/church_service.dart';
import '../../services/event_service.dart';
import '../../services/event_calendar_service.dart';
import '../../services/ministry_service.dart';
import '../../services/notification_service.dart';
import '../../models/event_model.dart';
import '../../models/ministry.dart';
import '../../utils/event_link.dart';
import '../../theme/app_theme.dart';

class EventsScreen extends StatefulWidget {
  const EventsScreen({
    super.key,
    this.showBottomMenu = true,
    this.initialMinistryId,
    this.initialMinistryName,
    this.openComposerOnReady = false,
  });

  final bool showBottomMenu;
  final String? initialMinistryId;
  final String? initialMinistryName;
  final bool openComposerOnReady;

  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> {
  final EventService _eventService = EventService();
  final EventCalendarService _eventCalendarService = EventCalendarService();
  final MinistryService _ministryService = MinistryService();
  final ChurchService _churchService = ChurchService();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _locationController = TextEditingController();
  final TextEditingController _eventUrlController = TextEditingController();

  String? _churchId;
  User? _currentUser;
  bool _isLoading = true;
  bool _isAddingEvent = false;
  bool _canAddMinistryEvent = false;
  List<MinistryManager> _managedMinistries = [];
  final Map<String, String> _churchNamesById = {};
  final Set<String> _loadingChurchNameIds = {};
  String? _selectedMinistryId;
  DateTime _selectedDate = DateTime.now();
  TimeOfDay _selectedTime = TimeOfDay.now();
  bool _showSharedEvents = false;
  DateTime? _selectedEventDate;
  DateTime _visibleWeek = _weekOf(DateTime.now());
  (bool, String?)? _eventsSource;
  Stream<List<EventModel>>? _eventsStream;

  static DateTime _weekOf(DateTime date) =>
      DateTime(date.year, date.month, date.day - date.weekday + 1);

  bool _eventVisibleToAllChurches = false;
  int _eventDurationMinutes = 60;
  String? _eventCreationRequestId;
  final Set<String> _rsvpEventIds = <String>{};
  final Set<String> _calendarSyncEventIds = <String>{};
  bool _calendarAutoSyncRunning = false;
  List<EventModel>? _pendingCalendarSyncEvents;
  bool _openedInitialComposer = false;

  @override
  void initState() {
    super.initState();
    _initUser();
  }

  Future<void> _initUser() async {
    _currentUser = Supabase.instance.client.auth.currentUser;
    if (_currentUser != null) {
      try {
        final userData = await Supabase.instance.client
            .from('users')
            .select('placeId')
            .eq('uid', _currentUser!.id)
            .single();

        if (mounted) {
          setState(() {
            _churchId = userData['placeId'];
            _isLoading = false;
          });
        }
        await _loadMinistryAccess();
      } catch (e) {
        if (mounted) setState(() => _isLoading = false);
      }
    } else {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadMinistryAccess() async {
    final managedMinistries = await _ministryService.fetchMyManagedMinistries();
    if (!mounted) return;
    setState(() {
      _managedMinistries = managedMinistries;
      _canAddMinistryEvent =
          managedMinistries.any((manager) => manager.canCreateEvents);
    });
    if (widget.openComposerOnReady && !_openedInitialComposer) {
      final roleProvider =
          Provider.of<UserRoleProvider>(context, listen: false);
      final targetMinistryId = widget.initialMinistryId?.trim();
      final canCreateForTarget = roleProvider.canManageEvents ||
          managedMinistries.any((manager) =>
              manager.canCreateEvents &&
              manager.ministryId == targetMinistryId);
      if (targetMinistryId != null &&
          targetMinistryId.isNotEmpty &&
          canCreateForTarget) {
        _openedInitialComposer = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _showEventDialog(preselectedMinistryId: targetMinistryId);
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _locationController.dispose();
    _eventUrlController.dispose();
    super.dispose();
  }

  Future<void> _handleRSVP(EventModel event) async {
    final user = _currentUser;
    if (user == null || _rsvpEventIds.contains(event.id)) return;

    final isGoing = event.attendees.contains(user.id);
    _RsvpOptions? options;
    if (!isGoing) {
      options = await _showRsvpOptions(event);
      if (options == null || !mounted) return;
    }

    setState(() => _rsvpEventIds.add(event.id));
    try {
      if (!isGoing) {
        // The RSVP is still saved if OS push permission is declined: the
        // reminder also appears in Grace Connect's notification inbox.
        try {
          await NotificationService().ensurePushPermission();
        } catch (_) {
          // A device notification-services failure must not block the RSVP or
          // its in-app reminder.
        }
      }
      await _eventService.rsvpToEvent(
        event.id,
        !isGoing,
        reminderMinutes: options?.reminderMinutes ?? 1440,
      );

      var calendarMessage = '';
      if (!isGoing && options!.syncCalendar) {
        final status = await _eventCalendarService.sync(
          event,
          userId: user.id,
          reminderMinutes: options.reminderMinutes,
        );
        calendarMessage = switch (status) {
          EventCalendarSyncStatus.created => ' Added to your calendar.',
          EventCalendarSyncStatus.updated => ' Calendar reminder updated.',
          EventCalendarSyncStatus.unchanged => ' Calendar is already synced.',
          EventCalendarSyncStatus.permissionDenied =>
            ' RSVP saved, but calendar access was not enabled.',
          EventCalendarSyncStatus.unavailable =>
            ' RSVP saved, but the device calendar was unavailable.',
        };
      }

      if (isGoing &&
          await _eventCalendarService.hasCalendarCopy(
            user.id,
            event.id,
          )) {
        calendarMessage = await _offerCalendarRemoval(event, user.id);
      }

      if (mounted) {
        AppFeedback.show(
          context,
          isGoing
              ? 'RSVP cancelled.$calendarMessage'
              : 'RSVP confirmed. App reminder scheduled.$calendarMessage',
          type: isGoing ? AppFeedbackType.info : AppFeedbackType.success,
        );
      }
    } catch (error) {
      if (!mounted) return;
      AppFeedback.show(
        context,
        'Could not update RSVP: $error',
        type: AppFeedbackType.error,
      );
    } finally {
      if (mounted) setState(() => _rsvpEventIds.remove(event.id));
    }
  }

  Future<_RsvpOptions?> _showRsvpOptions(EventModel event) {
    var reminderMinutes = 1440;
    var syncCalendar = false;
    return showDialog<_RsvpOptions>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Confirm RSVP'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Grace Connect will remind you before “${event.title}”.'),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                // ignore: deprecated_member_use
                value: reminderMinutes,
                decoration: const InputDecoration(
                  labelText: 'App reminder',
                  prefixIcon: Icon(Icons.notifications_active_outlined),
                ),
                items: const [
                  DropdownMenuItem(value: 1440, child: Text('1 day before')),
                  DropdownMenuItem(value: 120, child: Text('2 hours before')),
                  DropdownMenuItem(value: 30, child: Text('30 minutes before')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() => reminderMinutes = value);
                  }
                },
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: syncCalendar,
                onChanged: (value) {
                  setDialogState(() => syncCalendar = value ?? false);
                },
                title: const Text('Sync to my device calendar'),
                subtitle: const Text(
                  'If selected, Grace Connect will ask for calendar access '
                  'to add this event, set the reminder, and keep the saved '
                  'calendar entry current when event details change.',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Not now'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                _RsvpOptions(
                  reminderMinutes: reminderMinutes,
                  syncCalendar: syncCalendar,
                ),
              ),
              child: const Text('Confirm RSVP'),
            ),
          ],
        ),
      ),
    );
  }

  Future<String> _offerCalendarRemoval(
    EventModel event,
    String userId,
  ) async {
    if (!mounted) return '';
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove calendar copy?'),
        content: const Text(
          'Your RSVP is cancelled. You can also remove the copy Grace Connect '
          'added to your device calendar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep it'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (remove == true) {
      final status = await _eventCalendarService.remove(
        event.id,
        userId: userId,
      );
      return switch (status) {
        EventCalendarSyncStatus.updated => ' Calendar copy removed.',
        EventCalendarSyncStatus.unchanged => ' No calendar copy was found.',
        EventCalendarSyncStatus.permissionDenied =>
          ' Calendar copy remains because calendar access is disabled.',
        EventCalendarSyncStatus.unavailable =>
          ' Calendar copy could not be removed on this device.',
        EventCalendarSyncStatus.created => '',
      };
    }
    return '';
  }

  MinistryManager? _selectedMinistryForEvent() {
    final selectedId = _selectedMinistryId;
    if (selectedId == null) return null;

    for (final manager in _managedMinistries) {
      if (manager.ministryId == selectedId) {
        return manager;
      }
    }
    return null;
  }

  String _sourceLabelForEvent(
    UserRoleProvider roleProvider,
    MinistryManager? selectedMinistry,
  ) {
    if (selectedMinistry != null) {
      return 'From ${selectedMinistry.ministryName}';
    }

    return roleProvider.hasRole('Pastor') ||
            roleProvider.hasRole('Senior Pastor') ||
            roleProvider.hasRole('Assistant Pastor') ||
            roleProvider.hasRole('Acting Pastor')
        ? "From the Pastor's Desk"
        : 'Church Event';
  }

  Future<void> _saveEvent([EventModel? existingEvent]) async {
    if (_isAddingEvent) return;

    if (_titleController.text.trim().isEmpty ||
        _descriptionController.text.trim().isEmpty) {
      AppFeedback.show(
        context,
        'Please add a title and event details.',
        type: AppFeedbackType.warning,
      );
      return;
    }

    if (_churchId == null || _currentUser == null) return;

    final rawEventUrl = _eventUrlController.text.trim();
    final normalizedEventUrl = EventLink.normalize(rawEventUrl);
    if (rawEventUrl.isNotEmpty && normalizedEventUrl == null) {
      AppFeedback.show(
        context,
        'Add a public HTTPS event link (for example, https://zoom.us/...).',
        type: AppFeedbackType.warning,
      );
      return;
    }

    setState(() => _isAddingEvent = true);
    final roleProvider = Provider.of<UserRoleProvider>(context, listen: false);
    final selectedMinistry = _selectedMinistryForEvent();
    final selectedMinistryId = selectedMinistry?.ministryId ??
        (existingEvent?.ministryId == _selectedMinistryId
            ? existingEvent?.ministryId
            : null);
    final selectedMinistryName = selectedMinistry?.ministryName ??
        (existingEvent?.ministryId == _selectedMinistryId
            ? existingEvent?.ministryName
            : null);

    if (!roleProvider.canManageEvents && selectedMinistryId == null) {
      setState(() => _isAddingEvent = false);
      AppFeedback.show(
        context,
        'Choose a ministry for this event.',
        type: AppFeedbackType.warning,
      );
      return;
    }

    final event = EventModel(
      id: existingEvent?.id ?? '',
      title: _titleController.text.trim(),
      description: _descriptionController.text.trim(),
      date: DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
        _selectedTime.hour,
        _selectedTime.minute,
      ),
      time: _selectedTime.format(context),
      location: _locationController.text.trim(),
      eventUrl: normalizedEventUrl,
      durationMinutes: _eventDurationMinutes,
      churchId: _churchId!,
      organizerId: existingEvent?.organizerId ?? _currentUser!.id,
      sourceLabel: selectedMinistryId != null
          ? 'From ${selectedMinistryName?.trim().isNotEmpty == true ? selectedMinistryName!.trim() : 'Ministry'}'
          : _sourceLabelForEvent(roleProvider, selectedMinistry),
      ministryId: selectedMinistryId,
      ministryName: selectedMinistryName ?? '',
      visibleToAllChurches: _eventVisibleToAllChurches,
      createdAt: existingEvent?.createdAt,
      attendees: existingEvent?.attendees ?? const [],
    );

    try {
      EventMutationResult result;
      if (existingEvent == null) {
        _eventCreationRequestId ??= const Uuid().v4();
        result = await _eventService.addEvent(
          event,
          requestId: _eventCreationRequestId,
        );
      } else {
        result = await _eventService.updateEvent(event);
      }

      _titleController.clear();
      _descriptionController.clear();
      _locationController.clear();
      _eventUrlController.clear();
      _selectedMinistryId = null;
      _eventVisibleToAllChurches = false;
      _eventDurationMinutes = 60;
      _eventCreationRequestId = null;

      if (mounted) {
        setState(() {
          _eventsSource = null;
          _selectedEventDate = null;
        });
        Navigator.pop(context);
        AppFeedback.show(
          context,
          existingEvent == null
              ? result.reusedExisting
                  ? 'Event was already posted. The existing copy is shown.'
                  : 'Event added successfully.'
              : 'Event updated successfully.',
          type: AppFeedbackType.success,
        );
      }
    } catch (e) {
      if (!mounted) return;
      AppFeedback.show(
        context,
        existingEvent == null
            ? 'Could not add event: $e'
            : 'Could not update event: $e',
        type: AppFeedbackType.error,
      );
    } finally {
      if (mounted) setState(() => _isAddingEvent = false);
    }
  }

  void _showAddEventDialog() {
    _showEventDialog();
  }

  void _showEditEventDialog(EventModel event) {
    _showEventDialog(existingEvent: event);
  }

  void _showEventDialog({
    EventModel? existingEvent,
    String? preselectedMinistryId,
  }) {
    final isEditing = existingEvent != null;
    _titleController.text = existingEvent?.title ?? '';
    _descriptionController.text = existingEvent?.description ?? '';
    _locationController.text = existingEvent?.location ?? '';
    _eventUrlController.text = existingEvent?.eventUrl ?? '';
    _selectedDate = existingEvent?.date.toLocal() ?? DateTime.now();
    _selectedTime = existingEvent != null
        ? TimeOfDay.fromDateTime(existingEvent.date.toLocal())
        : TimeOfDay.now();
    _eventVisibleToAllChurches = existingEvent?.visibleToAllChurches ?? false;
    _eventDurationMinutes = existingEvent?.durationMinutes ?? 60;
    _eventCreationRequestId = isEditing ? null : (const Uuid().v4());
    final roleProvider = Provider.of<UserRoleProvider>(context, listen: false);
    final ministryEventAccess =
        _managedMinistries.where((manager) => manager.canCreateEvents).toList();
    _selectedMinistryId = existingEvent?.ministryId ??
        preselectedMinistryId ??
        (roleProvider.canManageEvents
            ? null
            : ministryEventAccess.isNotEmpty
                ? ministryEventAccess.first.ministryId
                : null);

    final selectedEventMinistryId = existingEvent?.ministryId;
    final hasSelectedEventMinistry = selectedEventMinistryId != null &&
        selectedEventMinistryId.isNotEmpty &&
        !ministryEventAccess
            .any((manager) => manager.ministryId == selectedEventMinistryId);

    final sourceOptions = <DropdownMenuItem<String>>[
      if (roleProvider.canManageEvents)
        const DropdownMenuItem(
          value: 'church',
          child: Text('Church-wide event'),
        ),
      ...ministryEventAccess.map(
        (manager) => DropdownMenuItem(
          value: manager.ministryId,
          child: Text(manager.ministryName),
        ),
      ),
      if (hasSelectedEventMinistry)
        DropdownMenuItem(
          value: selectedEventMinistryId,
          child: Text(
            existingEvent?.ministryName.trim().isNotEmpty == true
                ? existingEvent!.ministryName.trim()
                : 'Assigned ministry',
          ),
        ),
    ];
    final showSourcePicker = sourceOptions.length > 1;

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Theme.of(dialogContext).cardTheme.color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          isEditing ? 'Edit Event' : 'Add New Event',
          style: Theme.of(dialogContext).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
        content: SingleChildScrollView(
          child: StatefulBuilder(
            builder: (context, setDialogState) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTextField(
                  controller: _titleController,
                  label: 'Title',
                  hint: 'e.g. Youth Revival Night',
                ),
                const SizedBox(height: 16),
                AppTextField(
                  controller: _descriptionController,
                  label: 'Event Details',
                  hint: 'What will be happening?',
                  maxLines: 4,
                ),
                const SizedBox(height: 16),
                AppTextField(
                  controller: _locationController,
                  label: 'Location',
                  hint: 'Main sanctuary, online, etc.',
                ),
                const SizedBox(height: 16),
                AppTextField(
                  controller: _eventUrlController,
                  label: 'Event link (optional)',
                  hint: 'https://zoom.us/... or registration page',
                  prefixIcon: Icons.link_outlined,
                  keyboardType: TextInputType.url,
                ),
                if (showSourcePicker) ...[
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    // ignore: deprecated_member_use
                    value: _selectedMinistryId ?? 'church',
                    decoration: const InputDecoration(
                      labelText: 'Hosted by',
                      prefixIcon: Icon(Icons.groups_outlined),
                    ),
                    items: sourceOptions,
                    onChanged: (value) {
                      setDialogState(() {
                        _selectedMinistryId = value == 'church' ? null : value;
                      });
                    },
                  ),
                ],
                const SizedBox(height: 16),
                _EventAudienceTile(
                  visibleToAllChurches: _eventVisibleToAllChurches,
                  onChanged: (value) {
                    setDialogState(() {
                      _eventVisibleToAllChurches = value;
                    });
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _PickerTile(
                        icon: Icons.calendar_month_outlined,
                        label: DateFormat('MMM d, yyyy').format(_selectedDate),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _selectedDate,
                            firstDate: DateTime.now()
                                .subtract(const Duration(days: 1)),
                            lastDate: DateTime.now()
                                .add(const Duration(days: 365 * 2)),
                          );
                          if (picked != null) {
                            setDialogState(() => _selectedDate = picked);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _PickerTile(
                        icon: Icons.schedule_outlined,
                        label: _selectedTime.format(context),
                        onTap: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: _selectedTime,
                          );
                          if (picked != null) {
                            setDialogState(() => _selectedTime = picked);
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  // ignore: deprecated_member_use
                  value: _eventDurationMinutes,
                  decoration: const InputDecoration(
                    labelText: 'Duration',
                    prefixIcon: Icon(Icons.timelapse_outlined),
                  ),
                  items: const [
                    DropdownMenuItem(value: 30, child: Text('30 minutes')),
                    DropdownMenuItem(value: 60, child: Text('1 hour')),
                    DropdownMenuItem(value: 120, child: Text('2 hours')),
                    DropdownMenuItem(value: 180, child: Text('3 hours')),
                    DropdownMenuItem(value: 240, child: Text('4 hours')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => _eventDurationMinutes = value);
                    }
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isAddingEvent ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: _isAddingEvent ? null : () => _saveEvent(existingEvent),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.primary,
              foregroundColor: Theme.of(dialogContext).colorScheme.onPrimary,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: _isAddingEvent
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(isEditing ? 'Save' : 'Add'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteEvent(EventModel event) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          backgroundColor: theme.cardTheme.color,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Text('Delete Event?'),
          content: Text(
            'This will remove "${event.title}" and its RSVP list.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(dialogContext, true),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete'),
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.colorScheme.error,
                foregroundColor: theme.colorScheme.onError,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    try {
      await _eventService.deleteEvent(event.id);
      if (!mounted) return;
      setState(() => _eventsSource = null);
      AppFeedback.show(
        context,
        'Event deleted.',
        type: AppFeedbackType.success,
      );
    } catch (e) {
      if (!mounted) return;
      AppFeedback.show(
        context,
        'Could not delete event: $e',
        type: AppFeedbackType.error,
      );
    }
  }

  Future<void> _syncEventCalendar(EventModel event) async {
    final user = _currentUser;
    if (user == null || _calendarSyncEventIds.contains(event.id)) return;

    final reminderMinutes = await _eventCalendarService.savedReminderMinutes(
      user.id,
      event.id,
    );
    final reminderLabel = switch (reminderMinutes) {
      30 => '30-minute',
      120 => 'two-hour',
      _ => 'one-day',
    };
    if (!mounted) return;

    final proceed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sync this event?'),
        content: Text(
          'Grace Connect will request calendar access so it can add this '
          'event, set a $reminderLabel reminder, and update that same calendar entry '
          'if the organizer changes the details. Calendar access is never used '
          'unless you choose this option.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (proceed != true || !mounted) return;

    setState(() => _calendarSyncEventIds.add(event.id));
    final status = await _eventCalendarService.sync(
      event,
      userId: user.id,
      reminderMinutes: reminderMinutes,
    );
    if (mounted) {
      setState(() => _calendarSyncEventIds.remove(event.id));
      final (message, type) = switch (status) {
        EventCalendarSyncStatus.created => (
            'Event added to your calendar.',
            AppFeedbackType.success
          ),
        EventCalendarSyncStatus.updated => (
            'Calendar event updated.',
            AppFeedbackType.success
          ),
        EventCalendarSyncStatus.unchanged => (
            'Your calendar is already up to date.',
            AppFeedbackType.info
          ),
        EventCalendarSyncStatus.permissionDenied => (
            'Calendar access was not enabled.',
            AppFeedbackType.warning
          ),
        EventCalendarSyncStatus.unavailable => (
            'The device calendar is unavailable.',
            AppFeedbackType.error
          ),
      };
      AppFeedback.show(context, message, type: type);
    }
  }

  Future<void> _openEventLink(String link) async {
    final uri = EventLink.parse(link);
    if (uri == null ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      AppFeedback.show(
        context,
        'Could not open this event link.',
        type: AppFeedbackType.error,
      );
    }
  }

  void _queueCalendarRefresh(List<EventModel> events) {
    final user = _currentUser;
    if (user == null) return;
    _pendingCalendarSyncEvents = List<EventModel>.unmodifiable(events);
    if (_calendarAutoSyncRunning) return;
    _calendarAutoSyncRunning = true;
    unawaited(_drainCalendarRefreshes(user.id));
  }

  Future<void> _drainCalendarRefreshes(String userId) async {
    try {
      while (_pendingCalendarSyncEvents != null) {
        final events = _pendingCalendarSyncEvents!;
        _pendingCalendarSyncEvents = null;
        await _eventCalendarService.syncOutdated(events, userId: userId);
      }
    } finally {
      _calendarAutoSyncRunning = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final roleProvider = Provider.of<UserRoleProvider>(context);
    final hasChurch = _churchId?.trim().isNotEmpty == true;
    final showDiscoverEvents = !hasChurch || _showSharedEvents;
    final canAddEvent =
        hasChurch && (roleProvider.canManageEvents || _canAddMinistryEvent);
    final source = (showDiscoverEvents, _churchId);
    if (_eventsSource != source) {
      _eventsSource = source;
      _eventsStream = showDiscoverEvents
          ? _eventService.getPublicEvents()
          : _eventService.getEvents(_churchId!, includeSharedEvents: false);
    }

    return AppScaffold(
      title: 'Events',
      tutorialId: 'events',
      tutorialReady: !_isLoading,
      impliesLeading: false,
      showBottomMenu: widget.showBottomMenu,
      floatingActionButton: canAddEvent
          ? FloatingActionButton(
              backgroundColor: Theme.of(context).colorScheme.primary,
              onPressed: _showAddEventDialog,
              child: Icon(Icons.add,
                  color: Theme.of(context).colorScheme.onPrimary),
            ).tutorial('events.create')
          : null,
      body: _isLoading
          ? const Center(child: AppLoader())
          : Column(
              children: [
                _EventScopeSelector(
                  showSharedEvents: showDiscoverEvents,
                  hasChurch: hasChurch,
                  onChanged: (value) {
                    setState(() {
                      _showSharedEvents = value;
                      _selectedEventDate = null;
                    });
                  },
                ).tutorial('events.scope'),
                Expanded(
                  child: StreamBuilder<List<EventModel>>(
                    key: ValueKey(source),
                    stream: _eventsStream,
                    builder: (context, snapshot) => TutorialReadiness(
                        ready: snapshot.connectionState !=
                                ConnectionState.waiting &&
                            !snapshot.hasError,
                        child: Builder(builder: (context) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return ListView.builder(
                              padding: const EdgeInsets.all(16),
                              itemCount: 3,
                              itemBuilder: (_, __) =>
                                  const AppSkeletonListItem(),
                            );
                          }

                          if (snapshot.hasError) {
                            return Center(
                              child: Text('Error: ${snapshot.error}'),
                            );
                          }

                          final events = snapshot.data ?? [];
                          _queueChurchNameLoads(events);
                          _queueCalendarRefresh(events);

                          final filteredEvents = _selectedEventDate == null
                              ? events
                              : events
                                  .where((event) => DateUtils.isSameDay(
                                      event.date.toLocal(), _selectedEventDate))
                                  .toList();

                          return ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 90),
                            itemCount: filteredEvents.isEmpty
                                ? 2
                                : filteredEvents.length + 1,
                            itemBuilder: (context, index) {
                              if (index == 0) {
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    EventWeekStrip(
                                      start: _visibleWeek,
                                      selectedDay: _selectedEventDate,
                                      events: events,
                                      onWeekChanged: (step) => setState(() {
                                        _visibleWeek = DateTime(
                                          _visibleWeek.year,
                                          _visibleWeek.month,
                                          _visibleWeek.day + step * 7,
                                        );
                                        _selectedEventDate = null;
                                      }),
                                      onDaySelected: (day) => setState(() {
                                        _selectedEventDate =
                                            DateUtils.isSameDay(
                                                    day, _selectedEventDate)
                                                ? null
                                                : day;
                                      }),
                                    ),
                                    Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 10),
                                          child: Text(
                                            _selectedEventDate == null
                                                ? 'Upcoming'
                                                : DateFormat.MMMEd().format(
                                                    _selectedEventDate!),
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleLarge
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ),
                                        if (_selectedEventDate != null)
                                          TextButton(
                                            onPressed: () => setState(() =>
                                                _selectedEventDate = null),
                                            child: const Text('All upcoming'),
                                          ),
                                      ],
                                    ),
                                  ],
                                );
                              }
                              if (filteredEvents.isEmpty) {
                                return Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 20),
                                  child: Text(
                                    _selectedEventDate != null
                                        ? 'No upcoming events on this day.'
                                        : showDiscoverEvents
                                            ? 'No public upcoming events.'
                                            : 'No upcoming events.',
                                    style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant),
                                  ),
                                );
                              }
                              final event = filteredEvents[index - 1];
                              final isRsvped = _currentUser != null &&
                                  event.attendees.contains(_currentUser!.id);
                              final canViewRsvps =
                                  _canViewRsvpDetails(event, roleProvider);
                              final canManageEvent =
                                  _canManageEvent(event, roleProvider);

                              return EventCard(
                                event: event,
                                featured: index == 1,
                                viewerChurchId: _churchId ?? '',
                                churchName: _churchNamesById[event.churchId],
                                isRsvped: isRsvped,
                                canViewRsvps: canViewRsvps,
                                canManageEvent: canManageEvent,
                                isRsvpBusy: _rsvpEventIds.contains(event.id),
                                isCalendarBusy:
                                    _calendarSyncEventIds.contains(event.id),
                                onRsvp: () => _handleRSVP(event),
                                onCalendar: isRsvped
                                    ? () => _syncEventCalendar(event)
                                    : null,
                                onOpenLink: event.eventUrl == null
                                    ? null
                                    : () => _openEventLink(event.eventUrl!),
                                onViewRsvps: canViewRsvps
                                    ? () => _showRsvpDetails(event)
                                    : null,
                                onEdit: canManageEvent
                                    ? () => _showEditEventDialog(event)
                                    : null,
                                onDelete: canManageEvent
                                    ? () => _deleteEvent(event)
                                    : null,
                              ).tutorial('events.card', enabled: index == 1);
                            },
                          );
                        })),
                  ),
                ),
              ],
            ),
    );
  }

  bool _canViewRsvpDetails(EventModel event, UserRoleProvider roleProvider) {
    return _canManageEvent(event, roleProvider);
  }

  bool _canManageEvent(EventModel event, UserRoleProvider roleProvider) {
    if (_churchId == null || event.churchId != _churchId) return false;
    if (roleProvider.canManageEvents) return true;
    if (event.organizerId == _currentUser?.id) return true;
    final ministryId = event.ministryId;
    if (ministryId == null || ministryId.isEmpty) return false;
    return _managedMinistries.any(
      (manager) => manager.ministryId == ministryId && manager.canCreateEvents,
    );
  }

  Future<void> _showRsvpDetails(EventModel event) async {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        return FutureBuilder<List<EventRsvpDetail>>(
          future: _eventService.fetchRsvpDetails(event.id),
          builder: (context, snapshot) {
            final theme = Theme.of(context);
            final attendees = snapshot.data ?? const <EventRsvpDetail>[];
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.62,
              minChildSize: 0.36,
              maxChildSize: 0.9,
              builder: (context, scrollController) {
                return ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'RSVPs',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.pop(sheetContext),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    AppCard(
                      margin: EdgeInsets.zero,
                      child: Row(
                        children: [
                          Icon(
                            Icons.how_to_reg_outlined,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '${attendees.length} ${attendees.length == 1 ? 'person is' : 'people are'} going',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (snapshot.connectionState == ConnectionState.waiting)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: AppLoader(),
                        ),
                      )
                    else if (snapshot.hasError)
                      Text(
                        'Could not load RSVPs: ${snapshot.error}',
                        style: TextStyle(color: theme.colorScheme.error),
                      )
                    else if (attendees.isEmpty)
                      Text(
                        'No one has RSVP\'d yet.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    else
                      ...attendees.map(
                        (attendee) => _RsvpAttendeeTile(attendee: attendee),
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

  void _queueChurchNameLoads(List<EventModel> events) {
    final ownChurchId = _churchId;

    for (final event in events) {
      final eventChurchId = event.churchId.trim();
      if (eventChurchId.isEmpty ||
          eventChurchId == ownChurchId ||
          _churchNamesById.containsKey(eventChurchId) ||
          _loadingChurchNameIds.contains(eventChurchId)) {
        continue;
      }

      _loadingChurchNameIds.add(eventChurchId);
      _churchService.getChurch(eventChurchId).then((church) {
        if (!mounted) return;
        setState(() {
          _churchNamesById[eventChurchId] =
              church?.name.trim().isNotEmpty == true
                  ? church!.name.trim()
                  : _prettifyChurchIdentifier(eventChurchId);
          _loadingChurchNameIds.remove(eventChurchId);
        });
      });
    }
  }
}

class _EventScopeSelector extends StatelessWidget {
  const _EventScopeSelector({
    required this.showSharedEvents,
    required this.hasChurch,
    required this.onChanged,
  });

  final bool showSharedEvents;
  final bool hasChurch;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      color: theme.colorScheme.surface,
      child: SegmentedButton<bool>(
        segments: const [
          ButtonSegment(
            value: false,
            icon: Icon(Icons.church_outlined),
            label: Text('My Church'),
          ),
          ButtonSegment(
            value: true,
            icon: Icon(Icons.public_outlined),
            label: Text('Discover'),
          ),
        ],
        selected: {showSharedEvents},
        onSelectionChanged:
            hasChurch ? (values) => onChanged(values.first) : null,
      ),
    );
  }
}

class EventWeekStrip extends StatelessWidget {
  const EventWeekStrip({
    super.key,
    required this.start,
    required this.selectedDay,
    required this.events,
    required this.onWeekChanged,
    required this.onDaySelected,
  });

  final DateTime start;
  final DateTime? selectedDay;
  final List<EventModel> events;
  final ValueChanged<int> onWeekChanged;
  final ValueChanged<DateTime> onDaySelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final today = DateTime.now();
    final eventDays =
        events.map((event) => DateUtils.dateOnly(event.date.toLocal())).toSet();
    final days = List.generate(
        7, (index) => DateTime(start.year, start.month, start.day + index));

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 3, 8, 9),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 5),
                    child: Text(
                      DateFormat.yMMMM().format(start),
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => onWeekChanged(-1),
                  tooltip: 'Previous week',
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  onPressed: () => onWeekChanged(1),
                  tooltip: 'Next week',
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            LayoutBuilder(builder: (context, box) {
              final target = (MediaQuery.textScalerOf(context).scale(12) * 2.6)
                  .clamp(48.0, 112.0);
              final columns = box.maxWidth >= 7 * target
                  ? 7
                  : (box.maxWidth / target).floor().clamp(1, 4);
              return Wrap(
                alignment: WrapAlignment.center,
                runSpacing: 4,
                children: [
                  for (final day in days)
                    SizedBox(
                      width: box.maxWidth / columns,
                      child: Tooltip(
                        message: DateFormat.yMMMMEEEEd().format(day),
                        child: Semantics(
                          selected: DateUtils.isSameDay(day, selectedDay),
                          child: InkWell(
                            onTap: () => onDaySelected(day),
                            borderRadius: BorderRadius.circular(12),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Column(
                                children: [
                                  Text(
                                      DateFormat.E()
                                          .format(day)
                                          .characters
                                          .first,
                                      style: theme.textTheme.labelSmall),
                                  const SizedBox(height: 3),
                                  Container(
                                    alignment: Alignment.center,
                                    constraints: BoxConstraints(
                                        minHeight:
                                            MediaQuery.textScalerOf(context)
                                                    .scale(14) +
                                                16),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color:
                                          DateUtils.isSameDay(day, selectedDay)
                                              ? colors.primary
                                              : DateUtils.isSameDay(day, today)
                                                  ? colors.secondaryContainer
                                                  : null,
                                    ),
                                    child: Text(
                                      day.day.toString(),
                                      style:
                                          theme.textTheme.labelMedium?.copyWith(
                                        color: DateUtils.isSameDay(
                                                day, selectedDay)
                                            ? colors.onPrimary
                                            : colors.onSurface,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Container(
                                    width: 4,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: eventDays.contains(day)
                                          ? colors.secondary
                                          : null,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _EventAudienceTile extends StatelessWidget {
  const _EventAudienceTile({
    required this.visibleToAllChurches,
    required this.onChanged,
  });

  final bool visibleToAllChurches;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outline.withValues(alpha: 0.2),
        ),
      ),
      child: SwitchListTile.adaptive(
        value: visibleToAllChurches,
        onChanged: onChanged,
        secondary: Icon(
          visibleToAllChurches ? Icons.public_outlined : Icons.church_outlined,
          color: theme.colorScheme.primary,
        ),
        title: Text(
          visibleToAllChurches ? 'Visible to all churches' : 'My church only',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        subtitle: Text(
          visibleToAllChurches
              ? 'Members from other churches can see and RSVP.'
              : 'Only your church can see this event.',
        ),
      ),
    );
  }
}

class _PickerTile extends StatelessWidget {
  const _PickerTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Theme.of(context).dividerColor),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _EventAction { edit, delete }

class EventCard extends StatelessWidget {
  const EventCard({
    super.key,
    required this.event,
    this.featured = false,
    required this.viewerChurchId,
    this.churchName,
    required this.isRsvped,
    required this.canViewRsvps,
    required this.canManageEvent,
    required this.isRsvpBusy,
    required this.isCalendarBusy,
    required this.onRsvp,
    this.onCalendar,
    this.onOpenLink,
    this.onViewRsvps,
    this.onEdit,
    this.onDelete,
  });

  final EventModel event;
  final bool featured;
  final String viewerChurchId;
  final String? churchName;
  final bool isRsvped;
  final bool canViewRsvps;
  final bool canManageEvent;
  final bool isRsvpBusy;
  final bool isCalendarBusy;
  final VoidCallback onRsvp;
  final VoidCallback? onCalendar;
  final VoidCallback? onOpenLink;
  final VoidCallback? onViewRsvps;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    if (!featured) return _buildCard(context);
    return Theme(
      data: AppTheme.darkTheme,
      child: Builder(builder: _buildCard),
    );
  }

  Widget _buildCard(BuildContext context) {
    final theme = Theme.of(context);
    final date = DateFormat('EEEE, MMMM d, yyyy').format(event.date.toLocal());
    final isOtherChurch = event.churchId.trim().isNotEmpty &&
        event.churchId.trim() != viewerChurchId.trim();
    final displayChurchName = churchName?.trim().isNotEmpty == true
        ? churchName!.trim()
        : _prettifyChurchIdentifier(event.churchId);
    final compactChurch = _compactChurchLabel(displayChurchName);
    final sourceChipLabel = event.ministryName.trim().isNotEmpty
        ? event.ministryName.trim()
        : event.sourceLabel.trim();
    final showSourceChip = sourceChipLabel.isNotEmpty &&
        (event.ministryId?.trim().isNotEmpty ?? false);

    return AppCard(
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 47,
                padding: const EdgeInsets.symmetric(vertical: 5),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  '${DateFormat.MMM().format(event.date.toLocal()).toUpperCase()}\n${event.date.toLocal().day}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (showSourceChip)
                      Chip(
                        label: Text(sourceChipLabel),
                        avatar: const Icon(Icons.groups_outlined, size: 18),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (event.visibleToAllChurches)
                      const Chip(
                        label: Text('Shared'),
                        avatar: Icon(Icons.public_outlined, size: 18),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (isOtherChurch)
                      Tooltip(
                        message: displayChurchName,
                        child: Chip(
                          label: Text(compactChurch),
                          avatar: const Icon(Icons.church_outlined, size: 18),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    if (isRsvped)
                      const Chip(
                        label: Text('Going · reminder on'),
                        avatar: Icon(Icons.check_circle_outline, size: 18),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ),
              if (canManageEvent)
                PopupMenuButton<_EventAction>(
                  tooltip: 'Event actions',
                  icon: const Icon(Icons.more_horiz),
                  onSelected: (action) {
                    if (action == _EventAction.edit) {
                      onEdit?.call();
                    } else {
                      onDelete?.call();
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: _EventAction.edit,
                      child: ListTile(
                        leading: Icon(Icons.edit_outlined),
                        title: Text('Edit'),
                      ),
                    ),
                    PopupMenuItem(
                      value: _EventAction.delete,
                      child: ListTile(
                        leading: Icon(Icons.delete_outline),
                        title: Text('Delete'),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            event.title,
            style: featured
                ? GoogleFonts.lora(
                    fontSize: 26, color: theme.colorScheme.onSurface)
                : theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(event.description),
          const SizedBox(height: 14),
          _EventMeta(icon: Icons.calendar_today_outlined, label: date),
          const SizedBox(height: 6),
          _EventMeta(icon: Icons.access_time_outlined, label: event.time),
          if (event.location.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            _EventMeta(
              icon: Icons.place_outlined,
              label: event.location.trim(),
            ),
          ],
          if (event.eventUrl?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: onOpenLink,
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Open event link'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                alignment: Alignment.centerLeft,
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  text: isRsvped ? 'Cancel RSVP' : 'RSVP',
                  isSecondary: isRsvped,
                  isLoading: isRsvpBusy,
                  isFullWidth: true,
                  onPressed: isRsvpBusy ? null : onRsvp,
                  backgroundColor: isRsvped
                      ? Colors.transparent
                      : featured
                          ? theme.colorScheme.secondary
                          : theme.colorScheme.primary,
                  textColor: isRsvped
                      ? theme.colorScheme.primary
                      : featured
                          ? theme.colorScheme.onSecondary
                          : theme.colorScheme.onPrimary,
                ),
              ),
              if (isRsvped && onCalendar != null) ...[
                const SizedBox(width: 10),
                IconButton.filledTonal(
                  // Explicit colours: ThemeData.iconTheme's colour is adopted by
                  // IconButton as its foreground, which in light mode painted a
                  // near-black icon on the near-black primary background.
                  style: IconButton.styleFrom(
                    backgroundColor:
                        Theme.of(context).colorScheme.secondaryContainer,
                    foregroundColor:
                        Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
                  tooltip: 'Add or update device calendar',
                  onPressed: isCalendarBusy ? null : onCalendar,
                  icon: isCalendarBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.event_available),
                ),
              ],
              if (canViewRsvps && onViewRsvps != null) ...[
                const SizedBox(width: 10),
                IconButton.filledTonal(
                  // Explicit colours: ThemeData.iconTheme's colour is adopted by
                  // IconButton as its foreground, which in light mode painted a
                  // near-black icon on the near-black primary background.
                  style: IconButton.styleFrom(
                    backgroundColor:
                        Theme.of(context).colorScheme.secondaryContainer,
                    foregroundColor:
                        Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
                  tooltip: 'View RSVPs',
                  onPressed: onViewRsvps,
                  icon: Badge.count(
                    count: event.attendees.length,
                    isLabelVisible: event.attendees.isNotEmpty,
                    child: const Icon(Icons.groups_2_outlined),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _RsvpAttendeeTile extends StatelessWidget {
  const _RsvpAttendeeTile({required this.attendee});

  final EventRsvpDetail attendee;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final churchName = attendee.churchName.trim().isNotEmpty
        ? attendee.churchName.trim()
        : _prettifyChurchIdentifier(attendee.churchId);

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.16),
        child: Text(
          _initialFor(attendee.fullName),
          style: TextStyle(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      title: Text(
        attendee.fullName,
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      subtitle: attendee.isOtherChurch
          ? Text(churchName)
          : attendee.email.trim().isEmpty
              ? const Text('Your church')
              : Text(attendee.email),
      trailing: attendee.isOtherChurch
          ? Tooltip(
              message: churchName,
              child: Chip(
                label: Text(_compactChurchLabel(churchName)),
                visualDensity: VisualDensity.compact,
              ),
            )
          : null,
    );
  }
}

class _EventMeta extends StatelessWidget {
  const _EventMeta({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 16, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

String _compactChurchLabel(String churchName) {
  final clean = _prettifyChurchIdentifier(churchName);
  if (clean.length <= 24) return clean;
  final words = clean
      .replaceAll(RegExp(r'[^A-Za-z0-9 ]+'), ' ')
      .split(RegExp(r'\s+'))
      .where((word) =>
          word.length > 2 &&
          !{'the', 'and', 'of', 'for', 'church'}.contains(
            word.toLowerCase(),
          ))
      .toList();
  final acronym = words.take(5).map((word) => word[0].toUpperCase()).join();
  return acronym.length >= 2 ? acronym : clean.substring(0, 24);
}

String _prettifyChurchIdentifier(String value) {
  var clean = value.trim();
  if (clean.isEmpty) return 'Church';
  clean = clean.replaceFirst(RegExp(r'^(local|manual)_'), '');
  clean = clean.replaceAll(RegExp(r'[_-]+'), ' ');
  clean = clean.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.startsWith('church ') || clean.length > 48) return 'Other Church';

  final uppercaseWords = {'ntcog', 'cog', 'cogop', 'ja', 'jm'};
  return clean.split(' ').map((word) {
    final lower = word.toLowerCase();
    if (uppercaseWords.contains(lower)) return lower.toUpperCase();
    if (word.length <= 2) return lower;
    return '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}';
  }).join(' ');
}

String _initialFor(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '?';
  return trimmed.characters.first.toUpperCase();
}

class _RsvpOptions {
  const _RsvpOptions({
    required this.reminderMinutes,
    required this.syncCalendar,
  });

  final int reminderMinutes;
  final bool syncCalendar;
}
