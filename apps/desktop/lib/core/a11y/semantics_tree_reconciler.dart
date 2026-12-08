import 'dart:collection';

/// Result of reconciling one framework semantics update.
class SemanticsReconcilePlan {
  const SemanticsReconcilePlan({
    required this.emitIds,
    required this.childrenOf,
    required this.detachParents,
    required this.deferredIds,
    required this.movedIds,
  });

  /// Node ids that must be sent to the platform, in tree (BFS) order.
  final List<int> emitIds;

  /// Children (traversal order) to send for every id in [emitIds].
  final Map<int, List<int>> childrenOf;

  /// Old parents whose children must be stripped of topmost moved subtrees in
  /// a pre-detach update before [emitIds] is applied. Empty when no attached
  /// node changes parent.
  final Map<int, List<int>> detachParents;

  /// Dirty node ids withheld because they are unreachable from the root.
  final List<int> deferredIds;

  /// Already-attached node ids that change parent in this update.
  final List<int> movedIds;

  bool get isEmpty => emitIds.isEmpty && detachParents.isEmpty;
}

/// Turns incremental framework semantics updates into updates that the
/// Windows embedder's `AccessibilityBridge` can apply without corruption.
///
/// The Flutter 3.50 Windows bridge dereferences a null parent (access
/// violation in `CreateRemoveReparentedNodesUpdate`) once its `AXTree` is
/// corrupted by orphaned nodes, duplicate parents, partial moved subtrees, or
/// nested reparents.
///
/// This class mirrors the tree held by the platform. For every update it:
/// 1. Emits only nodes reachable from [rootId], never referencing [rootId] as
///    a child or creating cycles / duplicate parents.
/// 2. Computes [SemanticsReconcilePlan.detachParents] for topmost moved nodes
///    so a pre-detach update removes them cleanly before re-attachment,
///    preventing `CreateRemoveReparentedNodesUpdate` from ever running on
///    reparented nodes.
/// 3. Resends every moved or newly attached subtree in full.
/// 4. Defers unreachable dirty nodes until a later update attaches them.
class SemanticsTreeReconciler {
  static const int rootId = 0;

  final Map<int, List<int>> _children = <int, List<int>>{};
  final Map<int, int> _parent = <int, int>{};

  /// Whether [id] is currently part of the tree held by the platform.
  bool isAttached(int id) => _children.containsKey(id);

  int get attachedCount => _children.length;

  void reset() {
    _children.clear();
    _parent.clear();
  }

  /// [dirty] maps each updated node to its framework traversal children.
  /// [cachedChildren] returns the last known children of a node that is not
  /// dirty in this update, or null when no data for it has ever been seen.
  SemanticsReconcilePlan reconcile(
    Map<int, List<int>> dirty,
    List<int>? Function(int id) cachedChildren,
  ) {
    if (!isAttached(rootId) && !dirty.containsKey(rootId)) {
      return SemanticsReconcilePlan(
        emitIds: const <int>[],
        childrenOf: const <int, List<int>>{},
        detachParents: const <int, List<int>>{},
        deferredIds: dirty.keys.toList(growable: false),
        movedIds: const <int>[],
      );
    }
    final pass = _ReconcilePass(this, dirty, cachedChildren)..run();
    final plan = pass.toPlan();
    _commit(pass.childrenOf);
    return plan;
  }

  void _commit(Map<int, List<int>> childrenOf) {
    _children
      ..clear()
      ..addAll(childrenOf);
    _parent.clear();
    childrenOf.forEach((int parent, List<int> kids) {
      for (final int child in kids) {
        _parent[child] = parent;
      }
    });
  }
}

class _ReconcilePass {
  _ReconcilePass(this._tree, this._dirty, this._cachedChildren);

  final SemanticsTreeReconciler _tree;
  final Map<int, List<int>> _dirty;
  final List<int>? Function(int id) _cachedChildren;

  late final Map<int, int> _dirtyOwner;
  final Map<int, List<int>> childrenOf = <int, List<int>>{};
  final List<int> _order = <int>[];
  final Set<int> _reached = <int>{};
  final Set<int> _resend = <int>{};
  final List<int> _moved = <int>[];

  bool _hasData(int id) =>
      _dirty.containsKey(id) ||
      _tree.isAttached(id) ||
      _cachedChildren(id) != null;

  List<int> _sourceChildren(int id) {
    final fresh = _dirty[id];
    if (fresh != null) return fresh;
    if (_tree.isAttached(id)) return _tree._children[id]!;
    return _cachedChildren(id) ?? const <int>[];
  }

  /// Collects child claims only from dirty nodes that are reachable from
  /// [SemanticsTreeReconciler.rootId], so orphaned dirty subtrees cannot steal
  /// children from attached or reachable parents.
  Map<int, int> _computeReachableDirtyClaims() {
    final root = SemanticsTreeReconciler.rootId;
    final visited = <int>{root};
    final queue = Queue<int>()..add(root);
    final owners = <int, int>{};

    while (queue.isNotEmpty) {
      final id = queue.removeFirst();
      final isDirtyParent = _dirty.containsKey(id);
      for (final int child in _sourceChildren(id)) {
        if (child == root || child == id || !_hasData(child)) continue;
        if (isDirtyParent) owners.putIfAbsent(child, () => id);
        if (visited.add(child)) queue.add(child);
      }
    }
    return owners;
  }

  /// The parent that legitimately owns [id] after this update, or null when
  /// nobody claims it (it may then be adopted from cached child lists).
  int? _ownerOf(int id) {
    final claimed = _dirtyOwner[id];
    if (claimed != null) return claimed;
    final previous = _tree._parent[id];
    if (previous == null || _dirty.containsKey(previous)) return null;
    return previous;
  }

  void run() {
    _dirtyOwner = _computeReachableDirtyClaims();
    final root = SemanticsTreeReconciler.rootId;
    final queue = Queue<int>()..add(root);
    _reached.add(root);
    if (!_tree.isAttached(root)) _resend.add(root);
    while (queue.isNotEmpty) {
      final id = queue.removeFirst();
      _order.add(id);
      final kids = _acceptChildren(id);
      childrenOf[id] = kids;
      for (final int child in kids) {
        queue.add(child);
        _markResendIfNeeded(parent: id, child: child);
      }
    }
  }

  List<int> _acceptChildren(int id) {
    final accepted = <int>[];
    for (final int child in _sourceChildren(id)) {
      if (child == SemanticsTreeReconciler.rootId || child == id) continue;
      if (_reached.contains(child) || !_hasData(child)) continue;
      final owner = _ownerOf(child);
      if (owner != null && owner != id) continue;
      _reached.add(child);
      accepted.add(child);
    }
    return accepted;
  }

  void _markResendIfNeeded({required int parent, required int child}) {
    final previousParent = _tree._parent[child];
    final moved = _tree.isAttached(child) && previousParent != parent;
    if (moved) _moved.add(child);
    if (_resend.contains(parent) || previousParent != parent) {
      _resend.add(child);
    }
  }

  Map<int, List<int>> _computeDetachParents() {
    if (_moved.isEmpty) return const <int, List<int>>{};
    final movedSet = _moved.toSet();
    final topmostMoved = <int>{};
    for (final int id in movedSet) {
      if (!_hasAncestorIn(id, movedSet)) topmostMoved.add(id);
    }

    final detach = <int, List<int>>{};
    for (final int id in topmostMoved) {
      final oldParent = _tree._parent[id];
      if (oldParent == null || detach.containsKey(oldParent)) continue;
      final oldKids = _tree._children[oldParent] ?? const <int>[];
      detach[oldParent] = oldKids
          .where((int c) => !topmostMoved.contains(c))
          .toList(growable: false);
    }
    return detach;
  }

  bool _hasAncestorIn(int id, Set<int> candidates) {
    var cursor = _tree._parent[id];
    while (cursor != null) {
      if (candidates.contains(cursor)) return true;
      cursor = _tree._parent[cursor];
    }
    return false;
  }

  bool _mustEmit(int id) {
    if (_dirty.containsKey(id) || _resend.contains(id)) return true;
    final previous = _tree._children[id];
    return previous == null || !_sameList(previous, childrenOf[id]!);
  }

  static bool _sameList(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  SemanticsReconcilePlan toPlan() {
    final detachParents = _computeDetachParents();
    final emit = _order.where(_mustEmit).toList(growable: false);
    final deferred = _dirty.keys
        .where((int id) => !_reached.contains(id))
        .toList(growable: false);
    return SemanticsReconcilePlan(
      emitIds: emit,
      childrenOf: <int, List<int>>{
        for (final int id in emit) id: childrenOf[id]!,
      },
      detachParents: detachParents,
      deferredIds: deferred,
      movedIds: List<int>.unmodifiable(_moved),
    );
  }
}
