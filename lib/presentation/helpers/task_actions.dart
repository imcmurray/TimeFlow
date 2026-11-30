import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timeflow/domain/entities/task.dart';
import 'package:timeflow/domain/time/wall_clock.dart';
import 'package:timeflow/presentation/providers/task_provider.dart';
import 'package:timeflow/presentation/widgets/edit_scope_dialog.dart';
import 'package:timeflow/services/task_service.dart';

/// Task operations triggered from the UI, asking which occurrences a change
/// applies to when the task repeats.
class TaskActions {
  TaskActions(this._ref);

  final WidgetRef _ref;

  /// How long Undo is offered after a delete.
  static const Duration undoDuration = Duration(seconds: 6);

  TaskService get _service => _ref.read(taskServiceProvider);

  Future<void> toggleComplete(Task task) async {
    await _service.setCompleted(task, !task.isCompleted);
    HapticFeedback.lightImpact();
  }

  /// Deletes [task], asking about the series for repeating ones. Shows an
  /// undo snackbar for single tasks and occurrences. Returns whether anything
  /// was deleted.
  Future<bool> delete(BuildContext context, Task task) async {
    var scope = EditScope.thisOnly;
    if (task.isRecurring) {
      final chosen = await showEditScopeDialog(context, verb: 'delete');
      if (chosen == null) return false;
      scope = chosen;
    }
    if (!context.mounted) return false;
    final messenger = ScaffoldMessenger.maybeOf(context);
    // Read now: by the time Undo is tapped the caller may be gone (the editor
    // closes after deleting), and its ref with it.
    final repository = _ref.read(taskRepositoryProvider);
    await _service.delete(task, scope);
    if (scope == EditScope.thisOnly && !task.isRecurring) {
      final countdown = _UndoClock();
      messenger?.showSnackBar(
        SnackBar(
          // Undo lives in the content: which control it is depends on the
          // reduced-motion setting, read there.
          content: _UndoCountdown(
            clock: countdown,
            message: 'Deleted "${task.title}"',
            onUndo: () => repository.upsert(task),
          ),
          duration: undoDuration,
          behavior: SnackBarBehavior.floating,
          // Snackbars with an action persist by default, which left this one
          // on screen for good (#23). Let it time out and offer a close icon.
          persist: false,
          showCloseIcon: true,
        ),
      );
    }
    return true;
  }

  /// Moves [task] to start at [newStart], keeping its length.
  Future<void> move(BuildContext context, Task task, DateTime newStart) async {
    if (newStart == task.startTime) return;
    var scope = EditScope.thisOnly;
    if (task.isRecurring) {
      final chosen = await showEditScopeDialog(context, verb: 'move');
      if (chosen == null) return;
      scope = chosen;
    }
    final moved = task.copyWith(
      startTime: newStart,
      endTime: addWallMinutes(newStart, task.durationMinutes),
    );
    await _service.update(task, moved, scope);
    HapticFeedback.lightImpact();
  }
}

/// When one Undo snackbar was first shown. A snackbar can be built again, on
/// another page's Scaffold, and must carry on from where it was.
class _UndoClock {
  Duration? startedAt;
}

/// The Undo snackbar's content, showing how long Undo is left: a shrinking bar,
/// or with reduced motion a label that counts down the seconds.
class _UndoCountdown extends StatefulWidget {
  const _UndoCountdown({
    required this.clock,
    required this.message,
    required this.onUndo,
  });

  final _UndoClock clock;
  final String message;
  final VoidCallback onUndo;

  @override
  State<_UndoCountdown> createState() => _UndoCountdownState();
}

class _UndoCountdownState extends State<_UndoCountdown>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bar = AnimationController(
    vsync: this,
    duration: TaskActions.undoDuration,
  );
  Timer? _timer;
  bool? _reducedMotion;
  int _seconds = 1;
  bool _undone = false;

  /// Time left, counted from the first build of this snackbar.
  Duration get _remaining {
    final now = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    final startedAt = widget.clock.startedAt ??= now;
    final left = TaskActions.undoDuration - (now - startedAt);
    return left.isNegative ? Duration.zero : left;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (reducedMotion == _reducedMotion) return;
    _reducedMotion = reducedMotion;
    _timer?.cancel();
    _bar.stop();
    final left = _remaining;
    if (reducedMotion) {
      _seconds = (left.inMilliseconds / 1000).ceil().clamp(1, 60);
      if (_seconds > 1) {
        _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
          setState(() => _seconds--);
          if (_seconds <= 1) timer.cancel();
        });
      }
    } else {
      _bar.value =
          left.inMicroseconds / TaskActions.undoDuration.inMicroseconds;
      _bar.reverse();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _bar.dispose();
    super.dispose();
  }

  void _undo() {
    if (_undone) return;
    _undone = true;
    try {
      widget.onUndo();
    } finally {
      // Never leave the snackbar up with a button that no longer does anything.
      ScaffoldMessenger.of(
        context,
      ).hideCurrentSnackBar(reason: SnackBarClosedReason.action);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent =
        theme.snackBarTheme.actionTextColor ?? theme.colorScheme.inversePrimary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(widget.message)),
            const SizedBox(width: 8),
            if (_reducedMotion!)
              TextButton(
                key: const Key('undo-countdown'),
                style: TextButton.styleFrom(foregroundColor: accent),
                onPressed: _undo,
                child: Text('Undo (${_seconds}s)'),
              )
            else
              SnackBarAction(label: 'Undo', onPressed: widget.onUndo),
          ],
        ),
        if (!_reducedMotion!) ...[
          const SizedBox(height: 4),
          AnimatedBuilder(
            animation: _bar,
            builder: (context, _) => LinearProgressIndicator(
              key: const Key('undo-progress'),
              value: _bar.value,
              color: accent,
              backgroundColor: accent.withValues(alpha: 0.24),
            ),
          ),
        ],
      ],
    );
  }
}
