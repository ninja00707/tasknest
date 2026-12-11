import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tasknest/domain/repositories_impl/ticket_impl/ticket_impl.dart';
import 'package:tasknest/presentation/ticket/bloc/ticket_event.dart';
import 'package:tasknest/presentation/ticket/bloc/ticket_state.dart';
import 'package:tasknest/presentation/ticket/model/ticketmodel.dart';
import 'package:injectable/injectable.dart';

@injectable
class TicketBloc extends Bloc<TicketEvent, TicketState> {
  final TicketRepositoryImpl _dataSource;
  TicketModel? _lastLoadedTicket;
  StreamSubscription<TicketModel>? _ticketStreamSub;

  TicketBloc(this._dataSource) : super(TicketInitial()) {
    on<SelfAssignTicket>(_onSelfAssign);
    on<UpdateTicketStatus>(_onUpdateStatus);
    on<AssignTicketToEmployee>(_onAssignEmployee);
    on<TransferTicket>(_onTransfer);
    on<ReopenTicket>(_onReopen);
    on<UpdateTicketDescription>(_onUpdateDescription);
    on<UpdateTicketDetails>(_onUpdateDetails);
    on<SetTicketMembers>(_onSetMembers);
    on<CreateTicketEvent>(_onCreate);
    on<CreateSubTicketEvent>(_onCreateSubTicket);
    on<UpdateSubDeptProgressEvent>(_onUpdateSubDeptProgress);
    on<AssignSubDeptEmployeeEvent>(_onAssignSubDeptEmployee);
    on<SelfAssignSubDept>(_onSelfAssignSubDept);
    on<CompleteSubTicket>(_onCompleteSubTicket);
    on<ReopenSubDept>(_onReopenSubDept);
    on<AddTicketComment>(_onAddComment);
    on<LoadTicketDetail>(_onLoadTicketDetail);
    on<ClearTicketDetail>(_onClearTicketDetail);
    on<MarkTicketAsDone>(_onMarkTicketAsDone);
    on<FinalizeTicket>(_onFinalizeTicket);
    on<CloseTicket>(_onCloseTicket);
    on<DisputeTicket>(_onDisputeTicket);
    on<_TicketUpdatedFromStream>(_onTicketFromStream);
  }

  void _startWatching(int ticketId, {TicketModel? initial}) {
    _ticketStreamSub?.cancel();

    _ticketStreamSub = _dataSource.watchTicket(ticketId, initial: initial).listen(
      (ticket) {
        if (isClosed) return;
        _lastLoadedTicket = ticket;
        add(_TicketUpdatedFromStream(ticket));
      },
      onError: (_) {},
    );
  }

  void _stopWatching() {
    _ticketStreamSub?.cancel();
    _ticketStreamSub = null;
  }

  @override
  Future<void> close() {
    _stopWatching();
    return super.close();
  }

  String _getFriendlyErrorMessage(dynamic error) {
    String errorMessage = 'An unexpected error occurred.';
    if (error is String) {
      final regex = RegExp(r"message: '([^']+)'");
      final match = regex.firstMatch(error);
      if (match != null && match.groupCount > 0) {
        errorMessage = match.group(1)!;
      } else {
        errorMessage = error;
      }
    } else if (error is Exception) {
      errorMessage = error.toString();
    } else if (error is Error) {
      errorMessage = error.toString();
    }
    return errorMessage;
  }

  void _onTicketFromStream(
    _TicketUpdatedFromStream event,
    Emitter<TicketState> emit,
  ) {
    final current = state;
    if (current is TicketDetailLoaded) {
      final prev = current.ticket;
      final next = event.ticket;
      if (prev.id == next.id &&
          prev.status == next.status &&
          prev.overallProgress == next.overallProgress &&
          prev.lastUpdatedAt == next.lastUpdatedAt &&
          prev.assignedToId == next.assignedToId &&
          prev.reopenCount == next.reopenCount &&
          prev.description == next.description) {
        return;
      }
    }
    emit(TicketDetailLoaded(event.ticket));
  }

  Future<void> _onLoadTicketDetail(
    LoadTicketDetail event,
    Emitter<TicketState> emit,
  ) async {
    if (!event.silent) {
      emit(TicketActionInProgress());
    }
    try {
      final ticket = await _dataSource.getTicket(event.ticketId);
      _lastLoadedTicket = ticket;
      _startWatching(event.ticketId, initial: ticket);
      emit(TicketDetailLoaded(ticket));
    } catch (e) {
      if (!event.silent) {
        emit(TicketActionError(_getFriendlyErrorMessage(e)));
      }
      if (_lastLoadedTicket != null) {
        emit(TicketDetailLoaded(_lastLoadedTicket!));
      }
    }
  }

  Future<void> _onClearTicketDetail(
    ClearTicketDetail event,
    Emitter<TicketState> emit,
  ) async {
    _stopWatching();
    _lastLoadedTicket = null;
    emit(TicketInitial());
  }

  Future<void> _onSelfAssign(
    SelfAssignTicket event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      final updated = await _dataSource.selfAssign(event.ticketId);
      _lastLoadedTicket = updated;
      if (updated.parentTicketId != null) {
        await _promoteParentIfOpen(updated.parentTicketId!);
      }
      emit(TicketDetailLoaded(updated));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null)
        emit(TicketDetailLoaded(_lastLoadedTicket!));
    }
  }

  Future<void> _onUpdateStatus(
    UpdateTicketStatus event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      final updated = await _dataSource.updateStatus(
        event.ticketId,
        event.status,
        remark: event.remark,
      );
      _lastLoadedTicket = updated;
      emit(TicketDetailLoaded(updated));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null)
        emit(TicketDetailLoaded(_lastLoadedTicket!));
    }
  }

  Future<void> _onAssignEmployee(
    AssignTicketToEmployee event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      final updated = await _dataSource.assignToEmployee(
        event.ticketId,
        event.employeeId,
      );
      _lastLoadedTicket = updated;
      if (updated.parentTicketId != null) {
        await _promoteParentIfOpen(updated.parentTicketId!);
      }
      emit(TicketDetailLoaded(updated));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null)
        emit(TicketDetailLoaded(_lastLoadedTicket!));
    }
  }

  Future<void> _onTransfer(
    TransferTicket event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      final updated = await _dataSource.transferTicket(
        event.ticketId,
        event.targetDeptId,
        title: event.title,
        description: event.description,
      );
      _lastLoadedTicket = updated;
      emit(TicketDetailLoaded(updated));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null)
        emit(TicketDetailLoaded(_lastLoadedTicket!));
    }
  }

  Future<void> _onReopen(ReopenTicket event, Emitter<TicketState> emit) async {
    emit(TicketActionInProgress());
    try {
      final updated = await _dataSource.reopenTicket(event.ticketId);
      _lastLoadedTicket = updated;
      emit(TicketDetailLoaded(updated));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null)
        emit(TicketDetailLoaded(_lastLoadedTicket!));
    }
  }

  Future<void> _onUpdateDescription(
    UpdateTicketDescription event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      final updated = await _dataSource.updateDescription(
        event.ticketId,
        event.description,
      );
      _lastLoadedTicket = updated;
      emit(TicketDetailLoaded(updated));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null)
        emit(TicketDetailLoaded(_lastLoadedTicket!));
    }
  }

  Future<void> _onUpdateDetails(
    UpdateTicketDetails event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      final updated = await _dataSource.updateTicket(
        event.ticketId,
        event.fields,
      );
      _lastLoadedTicket = updated;
      emit(TicketDetailLoaded(updated));
      emit(TicketActionSuccess('Task updated successfully.'));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null) {
        emit(TicketDetailLoaded(_lastLoadedTicket!));
      }
    }
  }

  Future<void> _onSetMembers(
    SetTicketMembers event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      final members = await _dataSource.setTicketMembers(
        event.ticketId,
        event.memberIds,
      );
      final current = _lastLoadedTicket;
      if (current != null && current.id == event.ticketId) {
        final updated = current.copyWithMembers(members);
        _lastLoadedTicket = updated;
        emit(TicketDetailLoaded(updated));
      } else {
        add(LoadTicketDetail(event.ticketId, silent: true));
      }
      emit(TicketActionSuccess(
        event.memberIds.isEmpty
            ? 'Task members cleared.'
            : 'Task members updated (${event.memberIds.length}).',
      ));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null) {
        emit(TicketDetailLoaded(_lastLoadedTicket!));
      }
    }
  }

  Future<void> _onCreate(
    CreateTicketEvent event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      await _dataSource.createTicket(
        title: event.title,
        description: event.description,
        priority: event.priority,
        departmentIds: event.departmentIds,
        createdById: event.createdById,
        createdByDept: event.createdByDept,
        assignedToId: event.assignedToId,
        dueDate: event.dueDate,
        parentTicketId: event.parentTicketId,
        selfAssign: event.selfAssign,
        subTitle: event.subTitle,
        subDescription: event.subDescription,
        deptTickets: event.deptTickets?.map((d) => d.toJson()).toList(),
      );
      emit(TicketActionSuccess('Ticket created!'));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
    }
  }

  Future<void> _onCreateSubTicket(
    CreateSubTicketEvent event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      await _dataSource.createSubTicket(
        title: event.title,
        description: event.description,
        priority: event.priority,
        departments: event.departments,
        dueDate: event.dueDate,
        parentTicketId: event.parentTicketId,
      );
      emit(TicketActionSuccess('Sub-ticket created!'));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
    }
  }

  Future<void> _onUpdateSubDeptProgress(
    UpdateSubDeptProgressEvent event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      await _dataSource.updateSubDeptProgress(
        ticketId: event.ticketId,
        departmentId: event.departmentId,
        status: event.status,
        note: event.note,
      );
      await _emitActionReloaded(
        emit,
        event.ticketId,
        'Department progress updated!',
      );
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
    }
  }

  Future<void> _onAssignSubDeptEmployee(
    AssignSubDeptEmployeeEvent event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      await _dataSource.assignSubDeptToEmployee(
        ticketId: event.ticketId,
        departmentId: event.departmentId,
        employeeId: event.employeeId,
      );
      await _promoteParentIfOpen(event.ticketId);
      await _emitActionReloaded(
        emit,
        event.ticketId,
        'Department work assigned!',
      );
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
    }
  }

  Future<void> _onSelfAssignSubDept(
    SelfAssignSubDept event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      await _dataSource.selfAssignSubDept(event.ticketId, event.departmentId);
      await _promoteParentIfOpen(event.ticketId);
      await _emitActionReloaded(emit, event.ticketId, 'Task self-assigned!');
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
    }
  }

  Future<void> _promoteParentIfOpen(int ticketId) async {
    try {
      final ticket = await _dataSource.getTicket(ticketId);
      if (ticket.status == 'open') {
        await _dataSource.updateStatus(ticketId, 'in_progress');
      }
    } catch (_) {}
  }

  /// Emit the success snackbar, then reload the ticket so the actor's UI
  /// reflects the change immediately. The backend intentionally excludes the
  /// acting user from realtime fan-out, so without this the actor must refresh.
  Future<void> _emitActionReloaded(
    Emitter<TicketState> emit,
    int ticketId,
    String message,
  ) async {
    emit(TicketActionSuccess(message));
    try {
      final updated = await _dataSource.getTicket(ticketId);
      _lastLoadedTicket = updated;
      emit(TicketDetailLoaded(updated));
    } catch (_) {
      // Keep the success state; realtime/refresh will reconcile later.
    }
  }

  Future<void> _onReopenSubDept(
    ReopenSubDept event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      await _dataSource.reopenSubDept(event.ticketId, event.departmentId);
      await _emitActionReloaded(
        emit,
        event.ticketId,
        'Department task reopened!',
      );
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
    }
  }

  Future<void> _onCompleteSubTicket(
    CompleteSubTicket event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      await _dataSource.completeSubTicket(event.ticketId);
      await _emitActionReloaded(emit, event.ticketId, 'Sub-ticket done!');
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
    }
  }

  Future<void> _onAddComment(
    AddTicketComment event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      await _dataSource.addComment(event.ticketId, event.message);
      final updated = await _dataSource.getTicket(event.ticketId);
      _lastLoadedTicket = updated;
      emit(TicketDetailLoaded(updated));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null)
        emit(TicketDetailLoaded(_lastLoadedTicket!));
    }
  }

  Future<void> _onMarkTicketAsDone(
    MarkTicketAsDone event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      final updated = await _dataSource.updateStatus(
        event.ticketId,
        'closed',
        remark: event.remark,
      );
      _lastLoadedTicket = updated;
      emit(TicketDetailLoaded(updated));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null)
        emit(TicketDetailLoaded(_lastLoadedTicket!));
    }
  }

  Future<void> _onFinalizeTicket(
    FinalizeTicket event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      final updated = await _dataSource.updateStatus(
        event.ticketId,
        'closed',
        remark: event.remark,
      );
      _lastLoadedTicket = updated;
      emit(TicketDetailLoaded(updated));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null)
        emit(TicketDetailLoaded(_lastLoadedTicket!));
    }
  }

  Future<void> _onCloseTicket(
    CloseTicket event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      final updated = await _dataSource.updateStatus(
        event.ticketId,
        'closed',
        remark: event.remark,
      );
      _lastLoadedTicket = updated;
      emit(TicketDetailLoaded(updated));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null)
        emit(TicketDetailLoaded(_lastLoadedTicket!));
    }
  }

  Future<void> _onDisputeTicket(
    DisputeTicket event,
    Emitter<TicketState> emit,
  ) async {
    emit(TicketActionInProgress());
    try {
      final updated = await _dataSource.disputeTicket(
        event.ticketId,
        event.argument,
      );
      _lastLoadedTicket = updated;
      emit(TicketDetailLoaded(updated));
    } catch (e) {
      emit(TicketActionError(_getFriendlyErrorMessage(e)));
      if (_lastLoadedTicket != null)
        emit(TicketDetailLoaded(_lastLoadedTicket!));
    }
  }
}

class _TicketUpdatedFromStream extends TicketEvent {
  final TicketModel ticket;
  _TicketUpdatedFromStream(this.ticket);
  @override
  List<Object?> get props => [ticket.id, ticket.lastUpdatedAt];
}
