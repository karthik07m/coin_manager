import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/account_provider.dart';
import '../providers/transaction_provider.dart';

/// Holds back transaction and account updates from a tab that isn't on
/// screen. The menu keeps every tab alive, so without this each load redrew
/// all of them. A tab that missed an update gets it when it is shown again.
class TabGate extends StatefulWidget {
  final bool active;
  final Widget child;

  const TabGate({super.key, required this.active, required this.child});

  @override
  State<TabGate> createState() => _TabGateState();
}

class _TabGateState extends State<TabGate> {
  final _missed = <VoidCallback>{};

  @override
  void didUpdateWidget(TabGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active) return;
    for (final notify in _missed) {
      notify();
    }
    _missed.clear();
  }

  VoidCallback _listen(InheritedContext<Listenable?> element, Listenable value) {
    final notify = element.markNeedsNotifyDependents;
    void onChange() => widget.active ? notify() : _missed.add(notify);
    value.addListener(onChange);
    return () {
      value.removeListener(onChange);
      _missed.remove(notify);
    };
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
        providers: [
          InheritedProvider<TransactionProvider>.value(
              value: context.read<TransactionProvider>(),
              startListening: _listen),
          InheritedProvider<AccountProvider>.value(
              value: context.read<AccountProvider>(), startListening: _listen),
        ],
        child: widget.child,
      );
}
