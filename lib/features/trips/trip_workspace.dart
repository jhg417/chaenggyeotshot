import 'package:flutter/material.dart';

import '../auth/auth_gateway.dart';
import 'trip_controller.dart';
import 'trip_models.dart';
import 'trip_repository.dart';
import 'registration_dialog.dart';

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

  Future<void> _create() async {
    await showDialog<bool>(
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
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('나의 여행'),
      actions: [
        IconButton(
          tooltip: '로그아웃',
          onPressed: _signingOut ? null : _signOut,
          icon: const Icon(Icons.logout),
        ),
      ],
    ),
    body: AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
              child: Text(
                widget.email,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            Expanded(
              child: controller.loading && controller.trips.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : controller.error != null
                  ? _Message(
                      text: controller.error!,
                      action: '다시 시도',
                      onAction: controller.load,
                    )
                  : controller.trips.isEmpty
                  ? const _Message(text: '아직 여행이 없어요.\n첫 여행을 만들고 준비물을 챙겨보세요.')
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                      itemCount: controller.trips.length,
                      separatorBuilder: (_, index) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final trip = controller.trips[index];
                        return Card(
                          child: ListTile(
                            leading: const Icon(Icons.luggage_outlined),
                            title: Text(trip.name),
                            subtitle: Text('준비물 ${trip.itemCount}개'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => _TripDetail(
                                  controller: controller,
                                  trip: trip,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _create,
      icon: const Icon(Icons.add),
      label: const Text('여행 만들기'),
    ),
  );
}

class _TripDetail extends StatefulWidget {
  const _TripDetail({required this.controller, required this.trip});
  final TripController controller;
  final Trip trip;
  @override
  State<_TripDetail> createState() => _TripDetailState();
}

class _TripDetailState extends State<_TripDetail> {
  List<PackingItem> _items = [];
  bool _loading = true;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.controller.listItems(widget.trip.id);
      if (mounted) setState(() => _items = items);
    } catch (_) {
      if (mounted) setState(() => _error = '준비물을 불러오지 못했어요. 다시 시도해주세요.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    final saved = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => RegistrationDialog(
        item: true,
        onSave: (name, quantity, memo) async {
          await widget.controller.addItem(widget.trip.id, name, quantity, memo);
        },
      ),
    );
    if (mounted && saved == true) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.trip.name)),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _Message(text: _error!, action: '다시 시도', onAction: _load)
        : _items.isEmpty
        ? const _Message(text: '무엇을 챙겨갈까요?\n준비물 이름과 수량을 등록해주세요.')
        : ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            itemCount: _items.length,
            separatorBuilder: (_, index) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final item = _items[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: Text(item.name),
                  subtitle: item.memo.isEmpty ? null : Text(item.memo),
                  trailing: Text('${item.quantity}개'),
                ),
              );
            },
          ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _add,
      icon: const Icon(Icons.add),
      label: const Text('준비물 등록'),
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
