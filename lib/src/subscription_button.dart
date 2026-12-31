import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'models/workshop_item.dart';
import 'services/bridge.dart';

typedef SubscriptionChange = ({
  String id,
  bool subscribed,
  bool confirmedWrite,
});
final _changes = StreamController<SubscriptionChange>.broadcast(sync: true);
Stream<SubscriptionChange> get subscriptionChanges => _changes.stream;

int? get _session => ownershipBlock(snapshot.value) == null
    ? snapshot.value['sessionRevision'] as int?
    : null;

class SubscriptionButton extends StatefulWidget {
  const SubscriptionButton(this.item, {super.key, this.subscribedSession});
  final WorkshopItem item;
  final int? subscribedSession;

  @override
  State<SubscriptionButton> createState() => _SubscriptionButtonState();
}

class _SubscriptionButtonState extends State<SubscriptionButton> {
  int? session;
  bool? subscribed;
  bool? failedTarget;
  bool querying = false;
  bool writing = false;
  int request = 0;
  late final StreamSubscription<SubscriptionChange> changes;

  @override
  void initState() {
    super.initState();
    snapshot.addListener(_onSession);
    changes = subscriptionChanges.listen((change) {
      if (change.id != widget.item.id || (writing && !change.confirmedWrite)) {
        return;
      }
      request++;
      setState(() {
        subscribed = change.subscribed;
        failedTarget = null;
        querying = false;
        writing = false;
      });
    });
    _onSession(initial: true);
  }

  @override
  void dispose() {
    snapshot.removeListener(_onSession);
    changes.cancel();
    super.dispose();
  }

  void _onSession({bool initial = false}) {
    if (session == _session) return;
    request++;
    setState(() {
      session = _session;
      subscribed = initial && session != null && widget.subscribedSession == session
          ? true
          : null;
      failedTarget = null;
      querying = false;
      writing = false;
    });
    if (session != null && subscribed == null) _send();
  }

  Future<void> _send({bool? desired, bool manual = false}) async {
    final revision = session;
    final id = widget.item.id;
    final serial = ++request;
    setState(() {
      querying = desired == null;
      writing = desired != null;
    });
    try {
      final result = await channel.invokeMethod<bool>(
        desired == null ? 'workshopSubscription' : 'setWorkshopSubscription',
        {'id': id, 'sessionRevision': revision, 'subscribed': ?desired},
      );
      if (_session != revision || result == null) return;
      if (desired == null && (!mounted || request != serial)) return;
      // A read after a timeout can be the first confirmation of a successful write.
      _changes.add((
        id: id,
        subscribed: result,
        confirmedWrite: desired != null || failedTarget == result,
      ));
    } on PlatformException catch (error) {
      if (mounted && request == serial && (manual || desired != null)) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message ?? '订阅操作失败，请重试')));
        if (desired != null) {
          subscribed = null;
          failedTarget = desired;
        }
      }
    } finally {
      if (mounted && request == serial) {
        setState(() {
          querying = false;
          writing = false;
        });
      }
    }
  }

  Future<void> _tap() async {
    if (snapshot.value['auth'] != 'ready') return account(context);
    if (blockUnverified(context)) return;
    if (subscribed == null) return _send(manual: true);
    final serial = request;
    final desired = !subscribed!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(desired ? '确认订阅？' : '确认取消订阅？'),
        content: Text(
          desired
              ? '在 Steam 上订阅《${widget.item.title}》？'
              : '取消《${widget.item.title}》的 Steam 订阅？手机上的本地文件会保留。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted && serial == request) {
      await _send(desired: desired);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = querying || writing;
    final retry = session != null && subscribed == null;
    final active = subscribed == true;
    final colors = Theme.of(context).colorScheme;
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 54),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        foregroundColor: colors.primary,
        backgroundColor: active ? colors.primaryContainer : Colors.transparent,
        side: active
            ? BorderSide.none
            : BorderSide(
                color: colors.primary.withValues(alpha: .78),
                width: 1.3,
              ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        textStyle: Theme.of(context).textTheme.labelLarge
            ?.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      onPressed: busy ? null : _tap,
      child: busy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : retry
          ? const Tooltip(
              message: '重新查询订阅状态',
              child: Icon(Icons.refresh_rounded),
            )
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (active) ...[
                    const Icon(Icons.check_rounded, size: 18),
                    const SizedBox(width: 3),
                  ],
                  Text(active ? '已订阅' : '订阅', maxLines: 1),
                ],
              ),
            ),
    );
  }
}
