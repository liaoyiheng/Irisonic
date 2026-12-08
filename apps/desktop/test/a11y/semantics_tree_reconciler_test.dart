import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/a11y/semantics_tree_reconciler.dart';

/// Faithful Dart oracle of Flutter Windows `AccessibilityBridge::CommitUpdates`
/// and `ui::AXTree::Unserialize` invariants. Throws immediately if any update
/// would trigger a null-parent dereference in `CreateRemoveReparentedNodesUpdate`
/// or corrupt `ui::AXTree`.
class _WindowsAXBridgeOracle {
  int? rootId;
  final Map<int, List<int>> children = <int, List<int>>{};
  final Map<int, int?> parent = <int, int?>{};

  void applyBatch(Map<int, List<int>> updates) {
    if (updates.isEmpty) return;

    // 1. Simulate CreateRemoveReparentedNodesUpdate().
    // Every child that already exists in `tree_` MUST have a non-null parent!
    final reparentRemovals = <int, List<int>>{};
    for (final entry in updates.entries) {
      for (final int childId in entry.value) {
        if (!children.containsKey(childId)) continue;
        final existingParent = parent[childId];
        if (existingParent == null) {
          fail(
            'Null-parent crash in CreateRemoveReparentedNodesUpdate: '
            'node $childId is root or unparented, claimed by ${entry.key}',
          );
        }
        if (existingParent == entry.key) continue;
        reparentRemovals.putIfAbsent(
          existingParent,
          () => List<int>.from(children[existingParent]!),
        );
        final removed = reparentRemovals[existingParent]!.remove(childId);
        expect(
          removed,
          isTrue,
          reason: 'Old parent $existingParent must contain $childId',
        );
      }
    }

    if (reparentRemovals.isNotEmpty) {
      fail(
        'Pre-detach should prevent CreateRemoveReparentedNodesUpdate from '
        'ever firing; saw removals for ${reparentRemovals.keys.toList()}',
      );
    }

    // 2. Simulate AXTree::Unserialize(update) in tree order.
    if (rootId == null) {
      expect(
        updates.containsKey(SemanticsTreeReconciler.rootId),
        isTrue,
        reason: 'First update must establish rootId=0',
      );
      rootId = SemanticsTreeReconciler.rootId;
      children[rootId!] = <int>[];
      parent[rootId!] = null;
    }

    final newlyCreated = <int>{};
    for (final entry in updates.entries) {
      final id = entry.key;
      final newKids = entry.value;
      if (!children.containsKey(id)) {
        fail('Orphaned node $id in update (parent not in tree before child)');
      }

      final oldKids = children[id]!;
      final newKidSet = newKids.toSet();
      expect(
        newKidSet.length,
        newKids.length,
        reason: 'Duplicate child in node $id: $newKids',
      );

      // Delete removed old children and their subtrees.
      for (final int oldKid in oldKids) {
        if (!newKidSet.contains(oldKid)) {
          _deleteSubtree(oldKid);
        }
      }

      children[id] = List<int>.from(newKids);
      for (final int kid in newKids) {
        if (kid == rootId) {
          fail('Root node $rootId listed as child of $id');
        }
        if (children.containsKey(kid)) {
          expect(
            parent[kid],
            id,
            reason: 'Node $kid already owned by ${parent[kid]}, not $id',
          );
        } else {
          children[kid] = <int>[];
          parent[kid] = id;
          newlyCreated.add(kid);
        }
      }
    }

    // Every newly created node must have been explicitly sent in this batch.
    for (final int created in newlyCreated) {
      expect(
        updates.containsKey(created),
        isTrue,
        reason: 'Newly attached node $created missing from update batch',
      );
    }

    // Verify full tree connectivity and acyclicity from rootId.
    final visited = <int>{};
    void walk(int id) {
      expect(visited.add(id), isTrue, reason: 'Cycle detected at $id');
      for (final int kid in children[id]!) {
        expect(parent[kid], id);
        walk(kid);
      }
    }

    walk(rootId!);
    expect(visited.length, children.length, reason: 'Unreachable nodes in tree');
  }

  void _deleteSubtree(int id) {
    final kids = children.remove(id);
    parent.remove(id);
    if (kids == null) return;
    for (final int kid in kids) {
      _deleteSubtree(kid);
    }
  }
}

void main() {
  void applyPlan(
    SemanticsReconcilePlan plan,
    _WindowsAXBridgeOracle oracle,
  ) {
    if (plan.detachParents.isNotEmpty) {
      oracle.applyBatch(plan.detachParents);
    }
    if (plan.emitIds.isNotEmpty) {
      final batch = <int, List<int>>{
        for (final int id in plan.emitIds) id: plan.childrenOf[id]!,
      };
      oracle.applyBatch(batch);
    }
  }

  test('defers orphans on initial and subsequent updates', () {
    final reconciler = SemanticsTreeReconciler();
    final oracle = _WindowsAXBridgeOracle();
    final cache = <int, List<int>>{};

    SemanticsReconcilePlan step(Map<int, List<int>> dirty) {
      cache.addAll(dirty);
      final plan = reconciler.reconcile(dirty, (int id) => cache[id]);
      applyPlan(plan, oracle);
      return plan;
    }

    // Pre-root orphan update is completely withheld.
    final pre = step(<int, List<int>>{
      99: <int>[100],
      100: const <int>[],
    });
    expect(pre.emitIds, isEmpty);
    expect(pre.deferredIds, containsAll(<int>[99, 100]));

    // Root attaches along with an unreachable orphan 50.
    final first = step(<int, List<int>>{
      0: <int>[1],
      1: const <int>[],
      50: const <int>[],
    });
    expect(first.emitIds, <int>[0, 1]);
    expect(first.deferredIds, <int>[50]);
    expect(oracle.rootId, 0);

    // Later frame attaches previously cached orphan 50 without 50 being dirty.
    final second = step(<int, List<int>>{
      1: <int>[50],
    });
    expect(second.emitIds, <int>[1, 50]);
    expect(oracle.parent[50], 1);
  });

  test('OverlayPortal grafting detaches cleanly and resends full subtree', () {
    final reconciler = SemanticsTreeReconciler();
    final oracle = _WindowsAXBridgeOracle();
    final cache = <int, List<int>>{};

    SemanticsReconcilePlan step(Map<int, List<int>> dirty) {
      cache.addAll(dirty);
      final plan = reconciler.reconcile(dirty, (int id) => cache[id]);
      applyPlan(plan, oracle);
      return plan;
    }

    step(<int, List<int>>{
      0: <int>[1, 2],
      1: <int>[3],
      2: const <int>[],
      3: <int>[4],
      4: const <int>[],
    });

    // Only parent 2 is dirty and claims node 3 (parent 1 and child 4 are not dirty).
    final plan = step(<int, List<int>>{
      2: <int>[3],
    });
    expect(plan.detachParents, <int, List<int>>{1: const <int>[]});
    expect(plan.movedIds, <int>[3]);
    expect(plan.emitIds, containsAll(<int>[1, 2, 3, 4]));
    expect(oracle.parent[3], 2);
    expect(oracle.parent[4], 3);
    expect(oracle.children[1], isEmpty);
  });

  test('nested reparenting detaches only topmost moved ancestor', () {
    final reconciler = SemanticsTreeReconciler();
    final oracle = _WindowsAXBridgeOracle();
    final cache = <int, List<int>>{};

    SemanticsReconcilePlan step(Map<int, List<int>> dirty) {
      cache.addAll(dirty);
      final plan = reconciler.reconcile(dirty, (int id) => cache[id]);
      applyPlan(plan, oracle);
      return plan;
    }

    step(<int, List<int>>{
      0: <int>[1, 2],
      1: <int>[3],
      2: const <int>[],
      3: <int>[4],
      4: <int>[5],
      5: const <int>[],
    });

    // Both 3 (under 1) and 4 (under 3) move to new parents in the same frame!
    final plan = step(<int, List<int>>{
      0: <int>[1, 2, 4],
      1: const <int>[],
      2: <int>[3],
      3: const <int>[],
    });
    expect(plan.detachParents.keys, <int>[1]);
    expect(oracle.parent[3], 2);
    expect(oracle.parent[4], 0);
    expect(oracle.parent[5], 4);
  });

  test('unreachable dirty node cannot steal a child and root is never reparented', () {
    final reconciler = SemanticsTreeReconciler();
    final oracle = _WindowsAXBridgeOracle();
    final cache = <int, List<int>>{};

    SemanticsReconcilePlan step(Map<int, List<int>> dirty) {
      cache.addAll(dirty);
      final plan = reconciler.reconcile(dirty, (int id) => cache[id]);
      applyPlan(plan, oracle);
      return plan;
    }

    step(<int, List<int>>{
      0: <int>[1],
      1: <int>[2],
      2: const <int>[],
    });

    // Orphan 99 claims node 2, and node 2 maliciously lists root 0 and itself.
    final plan = step(<int, List<int>>{
      99: <int>[2],
      2: <int>[0, 2],
    });
    expect(plan.deferredIds, <int>[99]);
    expect(oracle.parent[2], 1);
    expect(oracle.children[2], isEmpty);
    expect(oracle.parent[0], isNull);
  });

  test('randomized 400-frame fuzz sequence preserves all Windows AXTree invariants', () {
    final rng = Random(42);
    final reconciler = SemanticsTreeReconciler();
    final oracle = _WindowsAXBridgeOracle();
    final cache = <int, List<int>>{};

    cache[0] = <int>[1, 2, 3];
    cache[1] = const <int>[];
    cache[2] = const <int>[];
    cache[3] = const <int>[];
    applyPlan(reconciler.reconcile(Map<int, List<int>>.from(cache), (id) => cache[id]), oracle);

    for (var frame = 0; frame < 400; frame++) {
      final dirty = <int, List<int>>{};
      final nodeCount = 1 + rng.nextInt(10);
      for (var i = 0; i < nodeCount; i++) {
        final id = rng.nextInt(25);
        final kidCount = rng.nextInt(4);
        final kids = <int>[
          for (var k = 0; k < kidCount; k++) rng.nextInt(25),
        ];
        dirty[id] = kids;
        cache[id] = kids;
      }
      final plan = reconciler.reconcile(dirty, (int id) => cache[id]);
      applyPlan(plan, oracle);
    }
    expect(oracle.rootId, 0);
  });
}
