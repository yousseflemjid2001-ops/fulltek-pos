import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/fulltek_themes.dart';

enum TouchKeyboardMode { azerty, arabic, numeric }

enum TouchKeyboardDock { left, center, right }

/// Global controller for the built-in visual touch keyboard (AZERTY / Arabic / Numeric).
/// Automatically pops up whenever ANY [EditableText] receives focus on touch POS screens.
class TouchKeyboardController extends ChangeNotifier {
  TouchKeyboardController._();
  static final TouchKeyboardController instance = TouchKeyboardController._();

  /// Enabled by default on Web/POS touch terminals; disabled in headless unit tests unless toggled.
  bool autoOpenEnabled = kIsWeb;
  bool _visible = false;
  TouchKeyboardMode _mode = TouchKeyboardMode.azerty;
  TouchKeyboardDock _dock = TouchKeyboardDock.left;
  bool _shift = false;
  bool _capsLock = false;
  EditableTextState? _activeEditable;

  bool get visible =>
      _visible && _activeEditable != null && _activeEditable!.mounted;
  TouchKeyboardMode get mode => _mode;
  TouchKeyboardDock get dock => _dock;
  bool get shift => _shift;
  bool get capsLock => _capsLock;
  bool get isUppercase => _shift || _capsLock;
  EditableTextState? get activeEditable {
    final e = _activeEditable;
    if (e == null || !e.mounted) {
      _activeEditable = null;
      return null;
    }
    return e;
  }

  void setAutoOpen(bool enabled) {
    autoOpenEnabled = enabled;
    if (!enabled) {
      _visible = false;
      _activeEditable = null;
    }
    notifyListeners();
  }

  void setMode(TouchKeyboardMode next) {
    if (_mode == next) return;
    _mode = next;
    notifyListeners();
  }

  void setDock(TouchKeyboardDock next) {
    if (_dock == next) return;
    _dock = next;
    notifyListeners();
  }

  /// Cycles: lowercase -> Shift (1 letter) -> CAPS LOCK (permanent) -> lowercase
  void toggleShift() {
    if (!_shift && !_capsLock) {
      _shift = true;
      _capsLock = false;
    } else if (_shift && !_capsLock) {
      _shift = false;
      _capsLock = true;
    } else {
      _shift = false;
      _capsLock = false;
    }
    notifyListeners();
  }

  void openForEditable(
    EditableTextState editable, {
    TouchKeyboardMode? forcedMode,
  }) {
    if (!editable.mounted || editable.widget.readOnly) return;
    final changedTarget = _activeEditable != editable;
    _activeEditable = editable;
    if (changedTarget || !_visible || forcedMode != null) {
      _mode = forcedMode ?? _detectModeFor(editable);
      _shift = false;
      _capsLock = false;
    }
    _visible = true;
    notifyListeners();
  }

  void openForCurrentFocus({TouchKeyboardMode? forcedMode}) {
    final editable = findFocusedEditable();
    if (editable != null) {
      openForEditable(editable, forcedMode: forcedMode);
    }
  }

  void hide() {
    if (!_visible) return;
    _visible = false;
    notifyListeners();
  }

  /// Updates the tracked editable on focus change.
  /// CRITICAL POS UX: Never auto-pop the keyboard on programmatic `.requestFocus()`
  /// or `autofocus: true` (e.g. background USB barcode scanner focus after startup,
  /// adding an article, or completing a payment). Only open when [openedByUserTap] is true!
  void handleFocusChange({bool openedByUserTap = false}) {
    final editable = findFocusedEditable();
    if (editable == null) {
      if (_visible || _activeEditable != null) {
        _visible = false;
        _activeEditable = null;
        notifyListeners();
      }
      return;
    }
    final changedTarget = _activeEditable != editable;
    _activeEditable = editable;
    if (autoOpenEnabled && openedByUserTap && !editable.widget.readOnly) {
      if (changedTarget || !_visible) {
        _mode = _detectModeFor(editable);
        _shift = false;
        _capsLock = false;
        _visible = true;
      }
      notifyListeners();
    } else if (changedTarget && _visible) {
      // Focus moved programmatically away from the field being edited -> close keyboard cleanly
      _visible = false;
      notifyListeners();
    }
  }

  TouchKeyboardMode _detectModeFor(EditableTextState editable) {
    final kt = editable.widget.keyboardType;
    if (kt == TextInputType.number ||
        kt == const TextInputType.numberWithOptions(decimal: true) ||
        kt == const TextInputType.numberWithOptions(signed: true) ||
        kt ==
            const TextInputType.numberWithOptions(
                decimal: true, signed: true) ||
        kt == TextInputType.phone) {
      return TouchKeyboardMode.numeric;
    }
    return TouchKeyboardMode.azerty;
  }

  EditableTextState? findFocusedEditable() {
    final node = FocusManager.instance.primaryFocus;
    if (node == null || node is FocusScopeNode) return null;
    final ctx = node.context;
    if (ctx == null || !ctx.mounted) return null;
    if (ctx is StatefulElement && ctx.state is EditableTextState) {
      return ctx.state as EditableTextState;
    }
    final ancestor = ctx.findAncestorStateOfType<EditableTextState>();
    if (ancestor != null) return ancestor;
    EditableTextState? found;
    void visitor(Element el) {
      if (found != null) return;
      if (el is StatefulElement && el.state is EditableTextState) {
        final st = el.state as EditableTextState;
        if (st.widget.focusNode == node) {
          found = st;
        }
        return;
      }
      el.visitChildren(visitor);
    }

    ctx.visitChildElements(visitor);
    return found;
  }

  void insertText(String text) {
    final editable = _activeEditable;
    if (editable == null || !editable.mounted) return;
    final val = editable.textEditingValue;
    final sel = val.selection;
    final start = sel.isValid ? sel.start : val.text.length;
    final end = sel.isValid ? sel.end : val.text.length;
    final outText = (_mode == TouchKeyboardMode.azerty && isUppercase)
        ? text.toUpperCase()
        : text;
    final nextText = val.text.replaceRange(start, end, outText);
    final nextOffset = start + outText.length;
    editable.userUpdateTextEditingValue(
      val.copyWith(
        text: nextText,
        selection: TextSelection.collapsed(offset: nextOffset),
        composing: TextRange.empty,
      ),
      SelectionChangedCause.keyboard,
    );
    if (_shift && !_capsLock) {
      _shift = false;
    }
    notifyListeners();
  }

  void backspace() {
    final editable = _activeEditable;
    if (editable == null || !editable.mounted) return;
    final val = editable.textEditingValue;
    final sel = val.selection;
    final start = sel.isValid ? sel.start : val.text.length;
    final end = sel.isValid ? sel.end : val.text.length;
    if (start != end) {
      final nextText = val.text.replaceRange(start, end, '');
      editable.userUpdateTextEditingValue(
        val.copyWith(
          text: nextText,
          selection: TextSelection.collapsed(offset: start),
          composing: TextRange.empty,
        ),
        SelectionChangedCause.keyboard,
      );
    } else if (start > 0) {
      final nextText = val.text.replaceRange(start - 1, start, '');
      editable.userUpdateTextEditingValue(
        val.copyWith(
          text: nextText,
          selection: TextSelection.collapsed(offset: start - 1),
          composing: TextRange.empty,
        ),
        SelectionChangedCause.keyboard,
      );
    }
    notifyListeners();
  }

  void clearAll() {
    final editable = _activeEditable;
    if (editable == null || !editable.mounted) return;
    editable.userUpdateTextEditingValue(
      const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      ),
      SelectionChangedCause.keyboard,
    );
    notifyListeners();
  }

  void submitAndClose() {
    final editable = _activeEditable;
    if (editable != null && editable.mounted) {
      editable.performAction(TextInputAction.done);
    }
    hide();
  }
}

/// Root wrapper mounted inside [MaterialApp.builder] that floats the visual
/// Touch Keyboard at the bottom-left (leaving the right Cart/Checkout pane visible!).
class TouchKeyboardHost extends StatefulWidget {
  final Widget child;
  const TouchKeyboardHost({super.key, required this.child});

  @override
  State<TouchKeyboardHost> createState() => _TouchKeyboardHostState();
}

class _TouchKeyboardHostState extends State<TouchKeyboardHost> {
  final _kb = TouchKeyboardController.instance;
  final GlobalKey _keyboardPanelKey = GlobalKey();
  Offset? _pointerDownPos;
  bool _wasDrag = false;
  Offset? _lastTapGlobalPos;
  DateTime? _lastTapAt;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocus);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    FocusManager.instance.removeListener(_onFocus);
    super.dispose();
  }

  bool _onHardwareKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        _kb.visible &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _lastTapAt = null;
      _kb.hide();
      return true;
    }
    return false;
  }

  void _onFocus() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final editable = _kb.findFocusedEditable();
      final now = DateTime.now();
      final recentTap = !_wasDrag &&
          _lastTapGlobalPos != null &&
          _lastTapAt != null &&
          now.difference(_lastTapAt!).inMilliseconds <= 1200;
      final tappedInside = recentTap &&
          editable != null &&
          _isPointInsideTextField(editable.context, _lastTapGlobalPos!);
      if (tappedInside) {
        _lastTapAt = null;
      }
      _kb.handleFocusChange(openedByUserTap: tappedInside);
    });
  }

  bool _isPointInsideContext(BuildContext? ctx, Offset globalPos) {
    if (ctx == null || !ctx.mounted) return false;
    final ro = ctx.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize || !ro.attached) return false;
    final topLeft = ro.localToGlobal(Offset.zero);
    final rect = topLeft & ro.size;
    return rect.inflate(10).contains(globalPos);
  }

  /// Checks whether [globalPos] landed inside the clickable input area of [editableCtx]
  /// (including its [InputDecorator] vertical height and leading prefixIcon, while excluding
  /// trailing suffixIcon action buttons).
  bool _isPointInsideTextField(BuildContext? editableCtx, Offset globalPos) {
    if (editableCtx == null || !editableCtx.mounted) return false;
    final ro = editableCtx.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize || !ro.attached) return false;
    final editRect = ro.localToGlobal(Offset.zero) & ro.size;

    Rect? decRect;
    editableCtx.visitAncestorElements((el) {
      if (el.widget is InputDecorator) {
        final decRo = el.findRenderObject();
        if (decRo is RenderBox && decRo.hasSize && decRo.attached) {
          decRect = decRo.localToGlobal(Offset.zero) & decRo.size;
        }
        return false;
      }
      return true;
    });

    final isRtl = Directionality.maybeOf(editableCtx) == TextDirection.rtl;
    final leftPad = isRtl ? 10.0 : 48.0;
    final rightPad = isRtl ? 48.0 : 10.0;
    final top = decRect != null ? decRect!.top : editRect.top - 16.0;
    final bottom = decRect != null ? decRect!.bottom : editRect.bottom + 16.0;
    final hitRect = Rect.fromLTRB(
      editRect.left - leftPad,
      top - 4.0,
      editRect.right + rightPad,
      bottom + 4.0,
    );
    return hitRect.contains(globalPos);
  }

  void _handleGlobalPointerDown(PointerDownEvent event) {
    final pos = event.position;
    _pointerDownPos = pos;
    _wasDrag = false;
    if (_kb.visible) {
      // Keep keyboard open when tapping inside the keyboard itself or the active text field
      if (_isPointInsideContext(_keyboardPanelKey.currentContext, pos)) {
        _lastTapAt = null;
        return;
      }
      if (_isPointInsideTextField(_kb.activeEditable?.context, pos)) return;
      // Tapped outside -> hide keyboard cleanly. Keep autofocus scanner field focused for USB barcode readers!
      _lastTapAt = null;
      if (_kb.activeEditable?.widget.autofocus != true) {
        FocusManager.instance.primaryFocus?.unfocus();
      }
      _kb.hide();
      return;
    }
    _lastTapGlobalPos = pos;
    _lastTapAt = DateTime.now();
  }

  void _handleGlobalPointerMove(PointerMoveEvent event) {
    final down = _pointerDownPos;
    if (down != null && (event.position - down).distance > 24.0) {
      _wasDrag = true;
    }
  }

  void _handleGlobalPointerUp(PointerUpEvent event) {
    if (_wasDrag) return;
    final upPos = event.position;
    if (_kb.visible) return;
    _lastTapGlobalPos = upPos;
    _lastTapAt = DateTime.now();
    // If user explicitly tapped a TextField that ALREADY held focus (e.g. Market scanner bar),
    // FocusManager won't fire _onFocus(), so open the keyboard right here on tap release!
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _kb.visible || !_kb.autoOpenEnabled) return;
      if (_lastTapAt == null) return;
      final editable = _kb.findFocusedEditable();
      if (editable != null &&
          !editable.widget.readOnly &&
          _isPointInsideTextField(editable.context, upPos)) {
        _lastTapAt = null;
        _kb.openForEditable(editable);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handleGlobalPointerDown,
      onPointerMove: _handleGlobalPointerMove,
      onPointerUp: _handleGlobalPointerUp,
      child: AnimatedBuilder(
        animation: _kb,
        builder: (context, _) {
          final show = _kb.visible;
          return Stack(
            children: [
              Positioned.fill(child: widget.child),
              if (show)
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.36),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 16),
                    child: Center(
                      child: _DockedTouchKeyboardPanel(
                        key: _keyboardPanelKey,
                        kb: _kb,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _DockedTouchKeyboardPanel extends StatelessWidget {
  final TouchKeyboardController kb;
  const _DockedTouchKeyboardPanel({super.key, required this.kb});

  static const _azertyRows = <List<String>>[
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
    ['a', 'z', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
    ['q', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', 'm'],
    ['w', 'x', 'c', 'v', 'b', 'n', 'é', 'è', '-', '@'],
  ];

  static const _arabicRows = <List<String>>[
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
    ['ض', 'ص', 'ث', 'ق', 'ف', 'غ', 'ع', 'ه', 'خ', 'ح', 'ج'],
    ['ش', 'س', 'ي', 'ب', 'ل', 'ا', 'ت', 'ن', 'م', 'ك', 'ط'],
    ['ئ', 'ء', 'ؤ', 'ر', 'لا', 'ى', 'ة', 'و', 'ز', 'ظ', 'د'],
  ];

  static const _numRows = <List<String>>[
    ['7', '8', '9', '+'],
    ['4', '5', '6', '-'],
    ['1', '2', '3', '.'],
    ['00', '0', 'C', '⌫'],
  ];

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final screenW = MediaQuery.of(context).size.width;
    final editable = kb.activeEditable;
    final rawVal = editable?.textEditingValue.text ?? '';
    final isObscure = editable?.widget.obscureText == true;
    final preview = isObscure ? ('•' * rawVal.length) : rawVal;

    final double panelMaxW = kb.mode == TouchKeyboardMode.numeric
        ? 480.0
        : (screenW >= 1040 ? 960.0 : (screenW * 0.94).clamp(360.0, 960.0));

    return TextFieldTapRegion(
      child: Material(
        key: const Key('global_touch_keyboard'),
        elevation: 24,
        borderRadius: BorderRadius.circular(18),
        color: p.surface,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: panelMaxW),
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: p.primary, width: 2.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.48),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 1. Barre supérieure : sélecteurs FR / عربي / 123 + Effacer tout + ESC (Fermer)
                Row(
                  children: [
                    _modePill(
                      key: const Key('touch_kb_mode_fr'),
                      label: 'FR AZERTY',
                      active: kb.mode == TouchKeyboardMode.azerty,
                      onTap: () => kb.setMode(TouchKeyboardMode.azerty),
                      p: p,
                    ),
                    const SizedBox(width: 6),
                    _modePill(
                      key: const Key('touch_kb_mode_ar'),
                      label: 'عربي',
                      active: kb.mode == TouchKeyboardMode.arabic,
                      onTap: () => kb.setMode(TouchKeyboardMode.arabic),
                      p: p,
                    ),
                    const SizedBox(width: 6),
                    _modePill(
                      key: const Key('touch_kb_mode_num'),
                      label: '123',
                      active: kb.mode == TouchKeyboardMode.numeric,
                      onTap: () => kb.setMode(TouchKeyboardMode.numeric),
                      p: p,
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: kb.clearAll,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: p.warning.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: p.warning.withValues(alpha: 0.45)),
                        ),
                        child: Text(
                          'Eff',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            color: p.warning,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      key: const Key('touch_kb_close_btn'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: kb.hide,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: p.danger.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: p.danger.withValues(alpha: 0.45)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.close_rounded,
                                size: 17, color: p.danger),
                            const SizedBox(width: 4),
                            Text(
                              'ESC',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: p.danger,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // 2. Grand champ d'aperçu en direct (style caisse pro : texte bien visible avant validation)
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 54),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.primary, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  alignment: kb.mode == TouchKeyboardMode.arabic
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Text(
                    preview.isEmpty ? 'Tapez votre saisie ici...' : '$preview|',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: kb.mode == TouchKeyboardMode.arabic
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.3,
                      color: preview.isEmpty
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF0F172A),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (kb.mode == TouchKeyboardMode.numeric)
                  _buildNumericPad(p)
                else
                  _buildAlphaPad(
                    p,
                    kb.mode == TouchKeyboardMode.arabic
                        ? _arabicRows
                        : _azertyRows,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dockIconBtn({
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
    required PosPalette p,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(7),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: active ? p.primary.withValues(alpha: 0.2) : p.surfaceAlt,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: active ? p.primary : p.border),
        ),
        child: Icon(icon, size: 15, color: active ? p.primary : p.textMuted),
      ),
    );
  }

  Widget _modePill({
    required Key key,
    required String label,
    required bool active,
    required VoidCallback onTap,
    required PosPalette p,
  }) {
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? p.primary : p.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? p.primary : p.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w900,
            color: active ? p.onPrimary : p.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _buildNumericPad(PosPalette p) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in _numRows) ...[
          Row(
            children: row.map((k) {
              final isClear = k == 'C';
              final isBack = k == '⌫';
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(2.5),
                  child: _keyBtn(
                    key: Key('touch_kb_num_$k'),
                    label: k,
                    p: p,
                    height: 58,
                    bg: isClear
                        ? p.danger.withValues(alpha: 0.16)
                        : (isBack
                            ? p.warning.withValues(alpha: 0.16)
                            : p.surfaceAlt),
                    fg: isClear
                        ? p.danger
                        : (isBack ? p.warning : p.textPrimary),
                    onTap: () {
                      if (isClear) {
                        kb.clearAll();
                      } else if (isBack) {
                        kb.backspace();
                      } else {
                        kb.insertText(k);
                      }
                    },
                  ),
                ),
              );
            }).toList(),
          ),
        ],
        const SizedBox(height: 4),
        SizedBox(
          width: double.infinity,
          child: _keyBtn(
            label: '✓ Valider / Entrée',
            p: p,
            height: 54,
            bg: p.primary,
            fg: p.onPrimary,
            onTap: kb.submitAndClose,
          ),
        ),
      ],
    );
  }

  Widget _buildAlphaPad(
    PosPalette p,
    List<List<String>> rows,
  ) {
    final isAzerty = kb.mode == TouchKeyboardMode.azerty;
    final shiftLabel = kb.capsLock
        ? '⇪ CAPS'
        : (kb.shift ? '⇧ MAJ' : '⇧ maj');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows)
          Row(
            children: row.map((k) {
              final shown = (isAzerty && kb.isUppercase) ? k.toUpperCase() : k;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: _keyBtn(
                    key: Key('touch_kb_key_$k'),
                    label: shown,
                    p: p,
                    height: 54,
                    onTap: () => kb.insertText(k),
                  ),
                ),
              );
            }).toList(),
          ),
        const SizedBox(height: 6),
        Row(
          children: [
            if (isAzerty)
              Expanded(
                flex: 2,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: _keyBtn(
                    key: const Key('touch_kb_shift_btn'),
                    label: shiftLabel,
                    p: p,
                    height: 54,
                    bg: kb.isUppercase ? p.primary : p.surfaceAlt,
                    fg: kb.isUppercase ? p.onPrimary : p.textPrimary,
                    onTap: kb.toggleShift,
                  ),
                ),
              ),
            Expanded(
              flex: 5,
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: _keyBtn(
                  key: const Key('touch_kb_space_btn'),
                  label: kb.mode == TouchKeyboardMode.arabic ? 'مسافة' : 'Espace',
                  p: p,
                  height: 54,
                  onTap: () => kb.insertText(' '),
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: _keyBtn(
                  key: const Key('touch_kb_backspace_btn'),
                  label: '⌫ Effacer',
                  p: p,
                  height: 54,
                  bg: p.warning.withValues(alpha: 0.16),
                  fg: p.warning,
                  onTap: kb.backspace,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: _keyBtn(
                  key: const Key('touch_kb_ok_btn'),
                  label: '✓ Valider',
                  p: p,
                  height: 54,
                  bg: p.primary,
                  fg: p.onPrimary,
                  onTap: kb.submitAndClose,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _keyBtn({
    Key? key,
    required String label,
    required PosPalette p,
    required VoidCallback onTap,
    double height = 54,
    Color? bg,
    Color? fg,
  }) {
    return Material(
      color: bg ?? p.surfaceAlt,
      borderRadius: BorderRadius.circular(10),
      elevation: 2,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          height: height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border(
              top: BorderSide(color: p.border),
              left: BorderSide(color: p.border),
              right: BorderSide(color: p.border),
              bottom: BorderSide(
                color: p.border.withValues(alpha: 0.9),
                width: 3,
              ),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: fg ?? p.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
