import 'package:flutter/material.dart';

import '../trips/trip_repository.dart';
import 'storage_failure.dart';
import 'storage_health.dart';

bool storageCanWrite(TripRepository repository) =>
    repository is! SqliteTripRepository || repository.storageHealth.canWrite;
Listenable? repositoryStorageListenable(TripRepository repository) =>
    repository is SqliteTripRepository ? repository.storageHealth : null;

/// Uses the current session's repository only; recovery never creates a new DB.
Future<void> checkAndResumeStorage(TripRepository repository) async {
  if (repository is! SqliteTripRepository) return;
  if (!repository.storageHealth.isPaused) return;
  await repository.recheckStorage();
  await repository.resumeStorage();
}

class StorageRecoveryPanel extends StatefulWidget {
  const StorageRecoveryPanel({
    super.key,
    required this.health,
    required this.onCheck,
    required this.onResume,
    this.startup = false,
  });
  final StorageHealth health;
  final Future<void> Function() onCheck, onResume;
  final bool startup;
  @override
  State<StorageRecoveryPanel> createState() => _StorageRecoveryPanelState();
}

class _StorageRecoveryPanelState extends State<StorageRecoveryPanel> {
  bool _busy = false;
  String? _error;
  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is StorageFailure
              ? e.message
              : '자료 상태를 확인하지 못했어요. 자료를 지우지 않고 다시 확인할 수 있어요.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.health,
    builder: (context, _) {
      final health = widget.health, disabled = _busy || health.isChecking;
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.startup) ...[
              const Icon(Icons.storage_outlined, size: 40),
              const SizedBox(height: 16),
            ],
            Text('저장 자료 확인', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                health.confirmedSavePaused
                    ? '직전 저장은 확인됐어요. 추가 작업은 자료 상태를 확인한 뒤 계속할 수 있어요.'
                    : health.failure?.message ?? '저장된 자료의 상태를 확인해주세요.',
              ),
            ),
            const SizedBox(height: 8),
            const Text('자료를 삭제하거나 초기화하지 않아요. 확인 중에는 새 저장과 파일 정리를 멈춰요.'),
            if (health.readyToResume) ...[
              const SizedBox(height: 8),
              const Text(
                '자료를 다시 읽었어요. 기존 작업이 저장됐는지 확인하고 다시 사용할 수 있어요. 저장 공간이 충분하다는 보장은 아니에요.',
              ),
            ],
            if (disabled) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              const Text('자료 상태 확인 중…'),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const Key('storage-check'),
                  onPressed: disabled ? null : () => _perform(widget.onCheck),
                  child: const Text('자료 상태 다시 확인'),
                ),
                FilledButton(
                  key: const Key('storage-resume'),
                  onPressed: disabled || !health.readyToResume
                      ? null
                      : () => _perform(widget.onResume),
                  child: const Text('다시 사용'),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class RepositoryStorageBanner extends StatelessWidget {
  const RepositoryStorageBanner({
    super.key,
    required this.repository,
    this.onResumed,
    this.isSessionCurrent,
  });
  final TripRepository repository;
  final Future<void> Function()? onResumed;
  final bool Function()? isSessionCurrent;
  Future<void> _show(BuildContext context, SqliteTripRepository repo) async {
    final valid = isSessionCurrent ?? () => true;
    if (!valid()) return;
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: StorageRecoveryPanel(
            health: repo.storageHealth,
            onCheck: () async {
              if (!valid()) {
                throw const StorageFailure(StorageFailureCause.access);
              }
              await repo.recheckStorage();
              if (!valid()) {
                throw const StorageFailure(StorageFailureCause.access);
              }
            },
            onResume: () async {
              if (!valid()) {
                throw const StorageFailure(StorageFailureCause.access);
              }
              await repo.resumeStorage();
              if (!valid()) return;
              if (context.mounted) Navigator.pop(context);
              await onResumed?.call();
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = repository;
    if (repo is! SqliteTripRepository) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: repo.storageHealth,
      builder: (context, _) {
        final health = repo.storageHealth;
        if (!health.isPaused && !health.isChecking) {
          return const SizedBox.shrink();
        }
        return Material(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Icon(Icons.info_outline),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      health.confirmedSavePaused
                          ? '저장은 확인됨 · 추가 작업 보류'
                          : '자료 확인 필요 · 마지막 확인 상태',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _show(context, repo),
                  child: const Text('상태 확인'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class RepositoryStorageAction extends StatelessWidget {
  const RepositoryStorageAction({
    super.key,
    required this.repository,
    this.onResumed,
    this.isSessionCurrent,
  });
  final TripRepository repository;
  final Future<void> Function()? onResumed;
  final bool Function()? isSessionCurrent;
  @override
  Widget build(BuildContext context) {
    final repo = repository;
    if (repo is! SqliteTripRepository) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: repo.storageHealth,
      builder: (context, _) =>
          repo.storageHealth.isPaused || repo.storageHealth.isChecking
          ? IconButton(
              tooltip: '저장 자료 상태',
              onPressed: () => RepositoryStorageBanner(
                repository: repo,
                onResumed: onResumed,
                isSessionCurrent: isSessionCurrent,
              )._show(context, repo),
              icon: const Icon(Icons.info_outline),
            )
          : const SizedBox.shrink(),
    );
  }
}
