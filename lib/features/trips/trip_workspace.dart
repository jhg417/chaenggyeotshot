import '../records/inspection_record.dart';
import '../records/record_pages.dart';
import '../records/save_record_dialog.dart';

import 'package:flutter/material.dart';

import '../auth/auth_gateway.dart';
import 'trip_controller.dart';
import 'trip_detail_controller.dart';
import 'trip_models.dart';
import 'trip_repository.dart';
import 'registration_dialog.dart';
import 'confirmation_dialog.dart';
import 'return_targets_dialog.dart';

class TripWorkspace extends StatefulWidget {
  const TripWorkspace({
    super.key,
    required this.user,
    required this.auth,
    required this.repository,
  });
  final AuthUser user;
  final AuthGateway auth;
  final TripRepository repository;
  @override
  State<TripWorkspace> createState() => _TripWorkspaceState();
}

class _TripWorkspaceState extends State<TripWorkspace> {
  final _navigator = GlobalKey<NavigatorState>();
  late final _controller = TripController(
    ownerId: widget.user.id,
    repository: widget.repository,
  )..load();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NavigatorPopHandler<Object?>(
    onPopWithResult: (result) => _navigator.currentState!.maybePop(result),
    child: Navigator(
      key: _navigator,
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (_) => _TripsPage(
          controller: _controller,
          auth: widget.auth,
          email: widget.user.email,
        ),
      ),
    ),
  );
}

class _TripsPage extends StatefulWidget {
  const _TripsPage({
    required this.controller,
    required this.auth,
    required this.email,
  });
  final TripController controller;
  final AuthGateway auth;
  final String email;
  @override
  State<_TripsPage> createState() => _TripsPageState();
}

class _TripsPageState extends State<_TripsPage> {
  bool _signingOut = false;
  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    try {
      await widget.auth.signOut();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('로그아웃하지 못했어요. 다시 시도해주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Future<void> _create() => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => RegistrationDialog(
      item: false,
      onSave: (name, quantity, memo) async {
        await widget.controller.createTrip(name);
      },
    ),
  );
  Future<void> _edit(Trip trip) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => RegistrationDialog(
      item: false,
      editing: true,
      initialName: trip.name,
      onSave: (name, quantity, memo) async {
        await widget.controller.renameTrip(trip.id, name);
      },
    ),
  );
  Future<void> _delete(Trip trip) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => ConfirmationDialog(
      title: '여행 삭제',
      message: _tripDeleteMessage(trip),
      onConfirm: () => widget.controller.deleteTrip(trip.id),
    ),
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final controller = widget.controller;
      return PopScope(
        canPop: !controller.mutating,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('나의 여행'),
            actions: [
              IconButton(
                key: const Key('open-records'),
                tooltip: '점검 기록',
                onPressed: controller.mutating
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RecordListPage(session: controller),
                        ),
                      ),
                icon: const Icon(Icons.history),
              ),
              IconButton(
                tooltip: '로그아웃',
                onPressed: _signingOut || controller.mutating ? null : _signOut,
                icon: const Icon(Icons.logout),
              ),
            ],
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                child: Text(widget.email),
              ),
              if (controller.mutating)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24),
                  child: Text('저장 중…'),
                ),
              if (controller.error != null && controller.trips.isNotEmpty)
                _ErrorNotice(
                  message: controller.error!,
                  retry: controller.load,
                ),
              Expanded(
                child: controller.loading && controller.trips.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : controller.trips.isEmpty
                    ? _Message(
                        text:
                            controller.error ??
                            '아직 여행이 없어요.\n첫 여행을 만들고 준비물을 챙겨보세요.',
                        action: controller.error == null ? null : '다시 시도',
                        onAction: controller.load,
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                        itemCount: controller.trips.length,
                        separatorBuilder: (_, index) =>
                            const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final trip = controller.trips[index];
                          return Card(
                            child: ListTile(
                              leading: const Icon(Icons.luggage_outlined),
                              title: Text(trip.name),
                              subtitle: Text(
                                '준비물 ${trip.itemCount}항목 · 출발 ${trip.completedCount}/${trip.departureItemCount} 완료 · 복귀 ${trip.returnCompletedCount}/${trip.returnItemCount} 완료',
                              ),
                              trailing: PopupMenuButton<String>(
                                key: Key('trip-menu-${trip.id}'),
                                enabled: !controller.mutating,
                                onSelected: (value) {
                                  if (value == 'edit') {
                                    _edit(trip);
                                  } else {
                                    _delete(trip);
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('이름 수정'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('여행 삭제'),
                                  ),
                                ],
                              ),
                              onTap: controller.mutating
                                  ? null
                                  : () async {
                                      await Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder: (_) => _TripDetail(
                                            controller: controller,
                                            trip: trip,
                                          ),
                                        ),
                                      );
                                      if (mounted) await controller.load();
                                    },
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed:
                controller.mutating ||
                    controller.loading ||
                    controller.error != null
                ? null
                : _create,
            icon: const Icon(Icons.add),
            label: const Text('여행 만들기'),
          ),
        ),
      );
    },
  );
}

String _tripDeleteMessage(Trip trip) =>
    '‘${trip.name}’을 삭제할까요?\n준비물 ${trip.itemCount}항목과 출발·복귀 체크도 함께 삭제되며 되돌릴 수 없습니다.\n저장된 점검 기록은 점검 기록 화면에 남아요.';

class _TripDetail extends StatefulWidget {
  const _TripDetail({required this.controller, required this.trip});
  final TripController controller;
  final Trip trip;
  @override
  State<_TripDetail> createState() => _TripDetailState();
}

class _TripDetailState extends State<_TripDetail> {
  late final _detail = TripDetailController(
    session: widget.controller,
    trip: widget.trip,
  );
  late final _changes = Listenable.merge([_detail, widget.controller]);
  @override
  void initState() {
    super.initState();
    _detail.load();
  }

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  Future<void> _editTrip() => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => RegistrationDialog(
      item: false,
      editing: true,
      initialName: _detail.trip.name,
      onSave: (name, quantity, memo) => _detail.rename(name),
    ),
  );
  Future<void> _deleteTrip() async {
    final deleted = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => ConfirmationDialog(
        title: '여행 삭제',
        message: _tripDeleteMessage(_detail.trip),
        onConfirm: _detail.deleteTrip,
      ),
    );
    if (mounted && deleted == true) Navigator.of(context).pop();
  }

  Future<void> _editItem(PackingItem item) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => RegistrationDialog(
      item: true,
      editing: true,
      returnOnly: item.isReturnOnly,
      initialName: item.name,
      initialQuantity: item.quantity,
      initialMemo: item.memo,
      onSave: (name, quantity, memo) =>
          _detail.updateItem(item.id, name, quantity, memo),
    ),
  );
  Future<void> _deleteItem(PackingItem item) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => ConfirmationDialog(
      title: '준비물 삭제',
      message: '‘${item.name}’을 삭제할까요?\n이 준비물의 출발·복귀 체크도 함께 삭제되며 되돌릴 수 없습니다.',
      onConfirm: () => _detail.deleteItem(item.id),
    ),
  );
  Future<void> _add() => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => RegistrationDialog(
      item: true,
      returnOnly: _detail.returning,
      onSave: _detail.addItem,
    ),
  );

  Future<void> _manageTargets() => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => ReturnTargetsDialog(
      controller: _detail,
      onEdit: _editItem,
      onDelete: _deleteItem,
    ),
  );

  Future<void> _saveRecord() async {
    final record = await showDialog<InspectionRecordDetail>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => SaveRecordDialog(detail: _detail),
    );
    if (!mounted || record == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${stageLabel(record.summary.stage)} 기록을 저장했어요'),
        action: SnackBarAction(
          label: '기록 보기',
          onPressed: () {
            if (mounted && widget.controller.active) {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => RecordDetailPage(
                    session: widget.controller,
                    recordId: record.summary.id,
                  ),
                ),
              );
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _changes,
    builder: (context, _) {
      final busy = widget.controller.mutating;
      final canWrite =
          !busy && _detail.hasLoaded && !_detail.loading && !_detail.deleted;
      final visible = _detail.visibleItems;
      return PopScope(
        canPop: !busy,
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: busy ? null : () => Navigator.of(context).maybePop(),
              icon: const BackButtonIcon(),
            ),
            title: Text(_detail.trip.name),
            actions: [
              IconButton(
                key: const Key('trip-records'),
                tooltip: '이 여행 기록',
                onPressed: busy
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RecordListPage(
                            session: widget.controller,
                            tripId: _detail.trip.id,
                          ),
                        ),
                      ),
                icon: const Icon(Icons.history),
              ),
              PopupMenuButton<String>(
                key: const Key('detail-menu'),
                enabled: canWrite,
                onSelected: (value) {
                  if (value == 'edit') {
                    _editTrip();
                  } else {
                    _deleteTrip();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('여행 이름 수정')),
                  PopupMenuItem(value: 'delete', child: Text('여행 삭제')),
                ],
              ),
            ],
          ),
          body: !_detail.hasLoaded
              ? _detail.loading
                    ? const Center(child: CircularProgressIndicator())
                    : _Message(
                        text: _detail.loadError ?? '준비물을 불러오지 못했어요.',
                        action: '다시 시도',
                        onAction: _detail.load,
                      )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            children: [
                              ChoiceChip(
                                key: const Key('stage-departure'),
                                label: const Text('출발'),
                                selected: !_detail.returning,
                                onSelected: busy
                                    ? null
                                    : (_) => _detail.changeStage(
                                        ChecklistStage.departure,
                                      ),
                              ),
                              ChoiceChip(
                                key: const Key('stage-return'),
                                label: const Text('복귀'),
                                selected: _detail.returning,
                                onSelected: busy
                                    ? null
                                    : (_) => _detail.changeStage(
                                        ChecklistStage.returning,
                                      ),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              OutlinedButton.icon(
                                key: const Key('save-record'),
                                onPressed:
                                    canWrite && _detail.targetItems.isNotEmpty
                                    ? _saveRecord
                                    : null,
                                icon: const Icon(Icons.save_outlined),
                                label: Text(
                                  '${_detail.returning ? '복귀' : '출발'} 기록 저장',
                                ),
                              ),
                              if (_detail.returning)
                                TextButton.icon(
                                  onPressed: canWrite ? _manageTargets : null,
                                  icon: const Icon(Icons.tune),
                                  label: const Text('복귀 대상 관리'),
                                ),
                            ],
                          ),
                          if (_detail.targetItems.isEmpty)
                            const Text('저장할 대상이 없어요'),
                          Text(
                            _detail.returning ? '복귀 점검' : '출발 준비',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _detail.targetItems.isEmpty
                                ? (_detail.returning
                                      ? '복귀 대상 0항목 · 0%'
                                      : '준비물을 등록해주세요')
                                : '${_detail.completedCount} / ${_detail.targetItems.length}항목 완료 · ${(_detail.progress * 100).round()}%',
                            key: Key(
                              _detail.returning
                                  ? 'return-progress'
                                  : 'departure-progress',
                            ),
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(value: _detail.progress),
                          if (_detail.targetItems.isNotEmpty &&
                              _detail.completedCount ==
                                  _detail.targetItems.length)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                _detail.returning
                                    ? '복귀 준비물을 모두 확인했어요'
                                    : '출발 준비를 모두 확인했어요',
                              ),
                            ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              ChoiceChip(
                                key: const Key('filter-all'),
                                label: Text('전체 ${_detail.targetItems.length}'),
                                selected: !_detail.onlyIncomplete,
                                onSelected: (_) => _detail.filter(false),
                              ),
                              ChoiceChip(
                                key: const Key('filter-incomplete'),
                                label: Text(
                                  '미완료 ${_detail.targetItems.length - _detail.completedCount}',
                                ),
                                selected: _detail.onlyIncomplete,
                                onSelected: (_) => _detail.filter(true),
                              ),
                            ],
                          ),
                          if (busy)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text('저장 중…'),
                            ),
                        ],
                      ),
                    ),
                    if (_detail.loadError != null)
                      _ErrorNotice(
                        message: _detail.loadError!,
                        retry: busy ? null : _detail.load,
                      ),
                    if (_detail.saveError != null)
                      _ErrorNotice(
                        message: _detail.saveError!,
                        retry: busy ? null : _detail.load,
                      ),
                    Expanded(
                      child: visible.isEmpty
                          ? _Message(
                              text: _detail.targetItems.isEmpty
                                  ? (_detail.returning
                                        ? '복귀 대상 준비물이 없어요'
                                        : '무엇을 챙겨갈까요?\n준비물 이름과 수량을 등록해주세요.')
                                  : '미완료 준비물이 없어요.\n전체 목록에서 체크를 해제할 수 있어요.',
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                              itemCount: visible.length,
                              separatorBuilder: (_, index) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final item = visible[index];
                                return Card(
                                  child: ListTile(
                                    leading: Semantics(
                                      label:
                                          '${item.name} ${_detail.returning ? '복귀' : '출발'} 완료',
                                      child: Checkbox(
                                        key: Key('check-${item.id}'),
                                        value: item.isCheckedFor(_detail.stage),
                                        onChanged: canWrite
                                            ? (checked) => _detail.setChecked(
                                                item.id,
                                                checked!,
                                              )
                                            : null,
                                      ),
                                    ),
                                    title: Text(item.name),
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (_detail.returning)
                                          Text(
                                            item.isReturnOnly
                                                ? '여행 중 추가 · 복귀 전용'
                                                : '출발 체크: ${item.departureChecked ? '완료' : '미완료'}',
                                          ),
                                        if (item.memo.isNotEmpty)
                                          Text(item.memo),
                                      ],
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text('${item.quantity}개'),
                                        PopupMenuButton<String>(
                                          key: Key('item-menu-${item.id}'),
                                          enabled: canWrite,
                                          onSelected: (value) {
                                            if (value == 'edit') {
                                              _editItem(item);
                                            } else {
                                              _deleteItem(item);
                                            }
                                          },
                                          itemBuilder: (_) => const [
                                            PopupMenuItem(
                                              value: 'edit',
                                              child: Text('수정'),
                                            ),
                                            PopupMenuItem(
                                              value: 'delete',
                                              child: Text('삭제'),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: canWrite ? _add : null,
            icon: const Icon(Icons.add),
            label: Text(_detail.returning ? '복귀 준비물 추가' : '준비물 등록'),
          ),
        ),
      );
    },
  );
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.message, this.retry});
  final String message;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        Expanded(
          child: Text(
            message,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
        TextButton(onPressed: retry, child: const Text('다시 불러오기')),
      ],
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          if (action != null)
            TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    ),
  );
}
