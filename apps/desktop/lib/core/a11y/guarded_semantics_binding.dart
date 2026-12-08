import 'dart:collection';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'semantics_tree_reconciler.dart';

/// Custom [WidgetsFlutterBinding] that installs a Windows-safe semantics
/// update sanitizer to guard against Flutter 3.50 `AccessibilityBridge`
/// null-parent crashes (`CreateRemoveReparentedNodesUpdate`).
class IrisonicWidgetsBinding extends WidgetsFlutterBinding {
  static IrisonicWidgetsBinding? _instance;

  static WidgetsBinding ensureInitialized() {
    if (_instance != null) return _instance!;
    try {
      return WidgetsBinding.instance;
    } catch (error) {
      // Debug throws FlutterError; release throws TypeError via `instance!`.
      if (error is! FlutterError && error is! TypeError) rethrow;
      _instance = IrisonicWidgetsBinding();
      return _instance!;
    }
  }

  final GuardedSemanticsCoordinator _semanticsCoordinator =
      GuardedSemanticsCoordinator();

  @override
  void initInstances() {
    super.initInstances();
    addSemanticsEnabledListener(_onSemanticsEnabledChanged);
  }

  void _onSemanticsEnabledChanged() {
    if (!semanticsEnabled) {
      _semanticsCoordinator.reset();
    }
  }

  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() {
    if (kIsWeb || !Platform.isWindows) {
      return super.createSemanticsUpdateBuilder();
    }
    return _semanticsCoordinator.createBuilder(
      nativeFactory: super.createSemanticsUpdateBuilder,
      sendPreUpdate: _sendPreUpdate,
    );
  }

  void _sendPreUpdate(ui.SemanticsUpdate update) {
    final views = renderViews;
    if (views.isNotEmpty) {
      views.first.updateSemantics(update);
    } else {
      platformDispatcher.implicitView?.updateSemantics(update);
    }
  }
}

/// Coordinates node snapshot caching and tree reconciliation across frames.
class GuardedSemanticsCoordinator {
  static const int _maxCachedDetachedNodes = 4096;

  final SemanticsTreeReconciler _reconciler = SemanticsTreeReconciler();
  final LinkedHashMap<int, _SemanticsNodeSnapshot> _nodeCache =
      LinkedHashMap<int, _SemanticsNodeSnapshot>();

  void reset() {
    _reconciler.reset();
    _nodeCache.clear();
  }

  ui.SemanticsUpdateBuilder createBuilder({
    required ui.SemanticsUpdateBuilder Function() nativeFactory,
    required void Function(ui.SemanticsUpdate update) sendPreUpdate,
  }) {
    return _GuardedSemanticsUpdateBuilder(
      coordinator: this,
      nativeFactory: nativeFactory,
      sendPreUpdate: sendPreUpdate,
    );
  }

  void _cacheNode(_SemanticsNodeSnapshot snapshot) {
    _nodeCache.remove(snapshot.id);
    _nodeCache[snapshot.id] = snapshot;
  }

  void _pruneCache(Iterable<int> deferredIds) {
    if (_nodeCache.length <= _reconciler.attachedCount + _maxCachedDetachedNodes) {
      return;
    }
    final keep = deferredIds.toSet();
    final toRemove = <int>[];
    final excess =
        _nodeCache.length - (_reconciler.attachedCount + _maxCachedDetachedNodes);
    for (final int id in _nodeCache.keys) {
      if (toRemove.length >= excess) break;
      if (!_reconciler.isAttached(id) && !keep.contains(id)) {
        toRemove.add(id);
      }
    }
    for (final int id in toRemove) {
      _nodeCache.remove(id);
    }
  }
}

class _GuardedSemanticsUpdateBuilder implements ui.SemanticsUpdateBuilder {
  _GuardedSemanticsUpdateBuilder({
    required this.coordinator,
    required this.nativeFactory,
    required this.sendPreUpdate,
  });

  final GuardedSemanticsCoordinator coordinator;
  final ui.SemanticsUpdateBuilder Function() nativeFactory;
  final void Function(ui.SemanticsUpdate update) sendPreUpdate;

  final Map<int, List<int>> _dirtyChildren = <int, List<int>>{};
  final List<_CustomActionSnapshot> _customActions = <_CustomActionSnapshot>[];

  @override
  void updateNode({
    required int id,
    required ui.SemanticsFlags flags,
    required int actions,
    required int maxValueLength,
    required int currentValueLength,
    required int textSelectionBase,
    required int textSelectionExtent,
    required int platformViewId,
    required int scrollChildren,
    required int scrollIndex,
    required int traversalParent,
    required double scrollPosition,
    required double scrollExtentMax,
    required double scrollExtentMin,
    required ui.Rect rect,
    required String identifier,
    required String label,
    required List<ui.StringAttribute> labelAttributes,
    required String value,
    required List<ui.StringAttribute> valueAttributes,
    required String increasedValue,
    required List<ui.StringAttribute> increasedValueAttributes,
    required String decreasedValue,
    required List<ui.StringAttribute> decreasedValueAttributes,
    required String hint,
    required List<ui.StringAttribute> hintAttributes,
    required String tooltip,
    required ui.TextDirection? textDirection,
    required Float64List transform,
    required Float64List hitTestTransform,
    required Int32List childrenInTraversalOrder,
    required Int32List childrenInHitTestOrder,
    required Int32List additionalActions,
    int headingLevel = 0,
    String linkUrl = '',
    ui.SemanticsRole role = ui.SemanticsRole.none,
    required List<String>? controlsNodes,
    ui.SemanticsValidationResult validationResult =
        ui.SemanticsValidationResult.none,
    ui.SemanticsHitTestBehavior hitTestBehavior =
        ui.SemanticsHitTestBehavior.defer,
    required ui.SemanticsInputType inputType,
    required ui.Locale? locale,
    required String minValue,
    required String maxValue,
  }) {
    final traversalList = List<int>.from(childrenInTraversalOrder);
    final snapshot = _SemanticsNodeSnapshot(
      id: id,
      flags: flags,
      actions: actions,
      maxValueLength: maxValueLength,
      currentValueLength: currentValueLength,
      textSelectionBase: textSelectionBase,
      textSelectionExtent: textSelectionExtent,
      platformViewId: platformViewId,
      scrollChildren: scrollChildren,
      scrollIndex: scrollIndex,
      traversalParent: traversalParent,
      scrollPosition: scrollPosition,
      scrollExtentMax: scrollExtentMax,
      scrollExtentMin: scrollExtentMin,
      rect: rect,
      identifier: identifier,
      label: label,
      labelAttributes: List<ui.StringAttribute>.of(labelAttributes),
      value: value,
      valueAttributes: List<ui.StringAttribute>.of(valueAttributes),
      increasedValue: increasedValue,
      increasedValueAttributes: List<ui.StringAttribute>.of(
        increasedValueAttributes,
      ),
      decreasedValue: decreasedValue,
      decreasedValueAttributes: List<ui.StringAttribute>.of(
        decreasedValueAttributes,
      ),
      hint: hint,
      hintAttributes: List<ui.StringAttribute>.of(hintAttributes),
      tooltip: tooltip,
      textDirection: textDirection,
      transform: Float64List.fromList(transform),
      hitTestTransform: Float64List.fromList(hitTestTransform),
      childrenInTraversalOrder: traversalList,
      childrenInHitTestOrder: List<int>.from(childrenInHitTestOrder),
      additionalActions: Int32List.fromList(additionalActions),
      headingLevel: headingLevel,
      linkUrl: linkUrl,
      role: role,
      controlsNodes: controlsNodes == null
          ? null
          : List<String>.of(controlsNodes),
      validationResult: validationResult,
      hitTestBehavior: hitTestBehavior,
      inputType: inputType,
      locale: locale,
      minValue: minValue,
      maxValue: maxValue,
    );
    coordinator._cacheNode(snapshot);
    _dirtyChildren[id] = traversalList;
  }

  @override
  void updateCustomAction({
    required int id,
    String? label,
    String? hint,
    int overrideId = -1,
  }) {
    _customActions.add(
      _CustomActionSnapshot(
        id: id,
        label: label,
        hint: hint,
        overrideId: overrideId,
      ),
    );
  }

  @override
  ui.SemanticsUpdate build() {
    final plan = coordinator._reconciler.reconcile(
      _dirtyChildren,
      (int id) => coordinator._nodeCache[id]?.childrenInTraversalOrder,
    );

    if (plan.detachParents.isNotEmpty) {
      final detachBuilder = nativeFactory();
      plan.detachParents.forEach((int parentId, List<int> remainingChildren) {
        final snapshot = coordinator._nodeCache[parentId];
        if (snapshot != null) {
          snapshot.writeTo(detachBuilder, overrideChildren: remainingChildren);
        }
      });
      sendPreUpdate(detachBuilder.build());
    }

    final native = nativeFactory();
    for (final int id in plan.emitIds) {
      final snapshot = coordinator._nodeCache[id];
      if (snapshot == null) continue;
      snapshot.writeTo(native, overrideChildren: plan.childrenOf[id]!);
    }
    for (final action in _customActions) {
      native.updateCustomAction(
        id: action.id,
        label: action.label,
        hint: action.hint,
        overrideId: action.overrideId,
      );
    }

    coordinator._pruneCache(plan.deferredIds);
    return native.build();
  }
}

class _CustomActionSnapshot {
  const _CustomActionSnapshot({
    required this.id,
    required this.label,
    required this.hint,
    required this.overrideId,
  });

  final int id;
  final String? label;
  final String? hint;
  final int overrideId;
}

class _SemanticsNodeSnapshot {
  const _SemanticsNodeSnapshot({
    required this.id,
    required this.flags,
    required this.actions,
    required this.maxValueLength,
    required this.currentValueLength,
    required this.textSelectionBase,
    required this.textSelectionExtent,
    required this.platformViewId,
    required this.scrollChildren,
    required this.scrollIndex,
    required this.traversalParent,
    required this.scrollPosition,
    required this.scrollExtentMax,
    required this.scrollExtentMin,
    required this.rect,
    required this.identifier,
    required this.label,
    required this.labelAttributes,
    required this.value,
    required this.valueAttributes,
    required this.increasedValue,
    required this.increasedValueAttributes,
    required this.decreasedValue,
    required this.decreasedValueAttributes,
    required this.hint,
    required this.hintAttributes,
    required this.tooltip,
    required this.textDirection,
    required this.transform,
    required this.hitTestTransform,
    required this.childrenInTraversalOrder,
    required this.childrenInHitTestOrder,
    required this.additionalActions,
    required this.headingLevel,
    required this.linkUrl,
    required this.role,
    required this.controlsNodes,
    required this.validationResult,
    required this.hitTestBehavior,
    required this.inputType,
    required this.locale,
    required this.minValue,
    required this.maxValue,
  });

  final int id;
  final ui.SemanticsFlags flags;
  final int actions;
  final int maxValueLength;
  final int currentValueLength;
  final int textSelectionBase;
  final int textSelectionExtent;
  final int platformViewId;
  final int scrollChildren;
  final int scrollIndex;
  final int traversalParent;
  final double scrollPosition;
  final double scrollExtentMax;
  final double scrollExtentMin;
  final ui.Rect rect;
  final String identifier;
  final String label;
  final List<ui.StringAttribute> labelAttributes;
  final String value;
  final List<ui.StringAttribute> valueAttributes;
  final String increasedValue;
  final List<ui.StringAttribute> increasedValueAttributes;
  final String decreasedValue;
  final List<ui.StringAttribute> decreasedValueAttributes;
  final String hint;
  final List<ui.StringAttribute> hintAttributes;
  final String tooltip;
  final ui.TextDirection? textDirection;
  final Float64List transform;
  final Float64List hitTestTransform;
  final List<int> childrenInTraversalOrder;
  final List<int> childrenInHitTestOrder;
  final Int32List additionalActions;
  final int headingLevel;
  final String linkUrl;
  final ui.SemanticsRole role;
  final List<String>? controlsNodes;
  final ui.SemanticsValidationResult validationResult;
  final ui.SemanticsHitTestBehavior hitTestBehavior;
  final ui.SemanticsInputType inputType;
  final ui.Locale? locale;
  final String minValue;
  final String maxValue;

  void writeTo(
    ui.SemanticsUpdateBuilder builder, {
    required List<int> overrideChildren,
  }) {
    final allowed = overrideChildren.toSet();
    final filteredHitTest = <int>[
      for (final int child in childrenInHitTestOrder)
        if (allowed.contains(child)) child,
    ];
    if (filteredHitTest.length < overrideChildren.length) {
      final seen = filteredHitTest.toSet();
      for (final int child in overrideChildren) {
        if (seen.add(child)) filteredHitTest.add(child);
      }
    }
    builder.updateNode(
      id: id,
      flags: flags,
      actions: actions,
      maxValueLength: maxValueLength,
      currentValueLength: currentValueLength,
      textSelectionBase: textSelectionBase,
      textSelectionExtent: textSelectionExtent,
      platformViewId: platformViewId,
      scrollChildren: scrollChildren,
      scrollIndex: scrollIndex,
      traversalParent: traversalParent,
      scrollPosition: scrollPosition,
      scrollExtentMax: scrollExtentMax,
      scrollExtentMin: scrollExtentMin,
      rect: rect,
      identifier: identifier,
      label: label,
      labelAttributes: labelAttributes,
      value: value,
      valueAttributes: valueAttributes,
      increasedValue: increasedValue,
      increasedValueAttributes: increasedValueAttributes,
      decreasedValue: decreasedValue,
      decreasedValueAttributes: decreasedValueAttributes,
      hint: hint,
      hintAttributes: hintAttributes,
      tooltip: tooltip,
      textDirection: textDirection,
      transform: transform,
      hitTestTransform: hitTestTransform,
      childrenInTraversalOrder: Int32List.fromList(overrideChildren),
      childrenInHitTestOrder: Int32List.fromList(filteredHitTest),
      additionalActions: additionalActions,
      headingLevel: headingLevel,
      linkUrl: linkUrl,
      role: role,
      controlsNodes: controlsNodes,
      validationResult: validationResult,
      hitTestBehavior: hitTestBehavior,
      inputType: inputType,
      locale: locale,
      minValue: minValue,
      maxValue: maxValue,
    );
  }
}
