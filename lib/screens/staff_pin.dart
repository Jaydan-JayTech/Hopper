import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/settings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';

/// Asks for the staff PIN. Returns true if it's right (or no PIN is set yet).
Future<bool> askStaffPin(BuildContext context, Settings settings, {String? title}) async {
  if (settings.staffPinHash.isEmpty) return true;
  final pin = await showDialog<String>(
    context: context,
    builder: (_) => _PinDialog(settings: settings, title: title),
  );
  return pin != null;
}

/// Like [askStaffPin] but gives back the PIN typed (null if cancelled).
/// Used before going back to an older version, so the PIN can be saved in
/// the format that version understands.
Future<String?> askStaffPinText(BuildContext context, Settings settings, {String? title}) async {
  if (settings.staffPinHash.isEmpty) return '';
  return showDialog<String>(context: context, builder: (_) => _PinDialog(settings: settings, title: title));
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.settings, this.title});
  final Settings settings;
  final String? title;
  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _c = TextEditingController();
  final _focus = FocusNode();
  bool _wrong = false;
  Timer? _tick;
  int _lockTotal = 0; // seconds the current lock lasts, for the ring

  @override
  void initState() {
    super.initState();
    _startTicking();
  }

  /// While locked, tick every second so the countdown and ring move, then
  /// give the PIN box back by itself.
  void _startTicking() {
    final wait = widget.settings.pinWaitSeconds;
    if (wait <= 0) return;
    _lockTotal = wait;
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (widget.settings.pinWaitSeconds <= 0) {
        _tick?.cancel();
        setState(() => _wrong = false);
        _focus.requestFocus();
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final s = widget.settings;
    if (s.pinWaitSeconds > 0) return;
    final pin = _c.text;
    if (s.checkPin(pin)) {
      s.pinSucceeded();
      Navigator.pop(context, pin);
    } else {
      s.pinFailed();
      setState(() {
        _wrong = true;
        _c.clear();
      });
      _startTicking();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final wait = widget.settings.pinWaitSeconds;
    final locked = wait > 0;
    final total = _lockTotal <= 0 ? wait : _lockTotal;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const MonoLabel('Staff only'),
            const SizedBox(height: 6),
            Text(widget.title ?? 'Enter the staff PIN', style: display(26, c.ink)),
            if (widget.title != null) ...[
              const SizedBox(height: 4),
              Text('A member of staff can enter their PIN.', style: body(14, c.soft)),
            ],
            const SizedBox(height: 18),
            if (locked)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: c.warnBg, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  CountdownRing(seconds: wait, total: total, color: c.warnInk, track: c.warnInk.withValues(alpha: 0.2)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text('Too many wrong PINs. The box comes back when the ring runs out.',
                        style: body(14, c.warnInk, weight: FontWeight.w600, height: 1.4)),
                  ),
                ]),
              )
            else
              TextField(
                controller: _c,
                focusNode: _focus,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
                textAlign: TextAlign.center,
                style: display(30, c.ink),
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: c.bg,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.ink, width: 2)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.ink, width: 2)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.accent, width: 2)),
                ),
              ),
            if (!locked && _wrong) ...[
              const SizedBox(height: 10),
              Text('That’s not right. Try again.', textAlign: TextAlign.center, style: body(14, c.danger, weight: FontWeight.w600)),
            ],
            const SizedBox(height: 20),
            Row(children: [
              Expanded(child: ChunkyButton(label: 'Cancel', expand: true, onPressed: () => Navigator.pop(context))),
              const SizedBox(width: 12),
              Expanded(child: ChunkyButton(label: 'Unlock', kind: ButtonStyleKind.primary, expand: true, onPressed: locked ? null : _submit)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Lets staff set or change the PIN (4–8 digits).
Future<void> setStaffPin(BuildContext context, Settings settings) async {
  final c = TextEditingController();
  final colors = HopperColors.of(context);
  final pin = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('New staff PIN', style: display(24, colors.ink)),
      content: TextField(
        controller: c,
        autofocus: true,
        obscureText: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
        decoration: const InputDecoration(hintText: '4 to 8 numbers'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
      ],
    ),
  );
  c.dispose();
  if (pin == null) return;
  if (pin.length < 4) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The PIN needs at least 4 numbers')));
    }
    return;
  }
  settings.update((s) => s.staffPinHash = Settings.hashPin(pin));
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Staff PIN saved')));
  }
}
