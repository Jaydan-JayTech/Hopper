import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/settings.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Asks for the staff PIN. Returns true if it's right (or no PIN is set yet).
Future<bool> askStaffPin(BuildContext context, Settings settings) async {
  if (settings.staffPinHash.isEmpty) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _PinDialog(settings: settings),
  );
  return ok == true;
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.settings});
  final Settings settings;
  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _c = TextEditingController();
  bool _wrong = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final s = widget.settings;
    if (s.pinWaitSeconds > 0) {
      setState(() => _c.clear());
      return;
    }
    if (s.checkPin(_c.text)) {
      s.pinSucceeded();
      Navigator.pop(context, true);
    } else {
      s.pinFailed();
      setState(() {
        _wrong = true;
        _c.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const MonoLabel('Staff only'),
            const SizedBox(height: 6),
            Text('Enter the staff PIN', style: display(26, c.ink)),
            const SizedBox(height: 18),
            TextField(
              controller: _c,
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
            if (widget.settings.pinWaitSeconds > 0) ...[
              const SizedBox(height: 10),
              Text('Too many wrong PINs. Try again in ${(widget.settings.pinWaitSeconds / 60).ceil()} min.',
                  textAlign: TextAlign.center, style: body(14, c.danger, weight: FontWeight.w600)),
            ] else if (_wrong) ...[
              const SizedBox(height: 10),
              Text('That’s not right. Try again.', textAlign: TextAlign.center, style: body(14, c.danger, weight: FontWeight.w600)),
            ],
            const SizedBox(height: 20),
            Row(children: [
              Expanded(child: ChunkyButton(label: 'Cancel', expand: true, onPressed: () => Navigator.pop(context, false))),
              const SizedBox(width: 12),
              Expanded(child: ChunkyButton(label: 'Unlock', kind: ButtonStyleKind.primary, expand: true, onPressed: _submit)),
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
