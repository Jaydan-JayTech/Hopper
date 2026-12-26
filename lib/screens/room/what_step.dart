part of '../room_screens.dart';

// Step 2: who it's for (course / apprenticeship project / skip) and what was filmed.

// ---------- Step 2: what + whose ----------

class WhatStep extends StatefulWidget {
  const WhatStep({super.key});
  @override
  State<WhatStep> createState() => _WhatStepState();
}

class _WhatStepState extends State<WhatStep> {
  TextEditingController? _title;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _title ??= TextEditingController(text: AppScope.of(context).shootTitle);
  }

  @override
  void dispose() {
    _title?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final blocker = state.roomBlocker;

    return Column(children: [
      const RoomTopBar(middle: _StepChips(active: 1)),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(40, 30, 40, 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              flex: 5,
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Who’s it for?', style: display(36, c.ink)),
                  const SizedBox(height: 14),
                  Segmented<String>(
                    options: const [('course', 'Course'), ('project', 'Apprenticeship'), ('none', 'Skip')],
                    value: state.audience,
                    onChanged: state.setAudience,
                    pill: false,
                    height: 46,
                    expand: true,
                  ),
                  const SizedBox(height: 14),
                  AnimatedSwitcher(
                    duration: Motion.d(context, 260),
                    transitionBuilder: Motion.screenTransition,
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.topLeft,
                      children: [...previous, if (current != null) current],
                    ),
                    child: switch (state.audience) {
                      'course' => Wrap(key: const ValueKey('course'), spacing: 8, runSpacing: 8, children: [
                          for (final course in state.settings.courses)
                            _Chip(label: course, selected: state.course == course, onTap: () => state.setCourse(course)),
                        ]),
                      'project' => Column(key: const ValueKey('project'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text('Every shoot for a project goes in the same place.', style: body(14, c.soft)),
                          const SizedBox(height: 10),
                          for (final pj in state.settings.projects) _ProjectTile(name: pj),
                          _NewProject(onCreate: state.addProject),
                          if (state.project.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Text('How should “${state.project}” be laid out?', style: body(14, c.muted, weight: FontWeight.w600)),
                            const SizedBox(height: 8),
                            Wrap(spacing: 8, runSpacing: 8, children: [
                              for (final e in layoutNames.entries)
                                Tooltip(
                                  message: layoutDescriptions[e.key] ?? '',
                                  child: _Chip(label: e.value, selected: state.shootLayout == e.key, onTap: () => state.setProjectLayout(e.key)),
                                ),
                            ]),
                            const SizedBox(height: 6),
                            Text(layoutDescriptions[state.shootLayout] ?? '', style: body(13, c.soft)),
                          ],
                        ]),
                      _ => Text('No course or project: the shoot goes in the preset’s folder.',
                          key: const ValueKey('none'), style: body(14, c.soft)),
                    },
                  ),
                  const SizedBox(height: 16),
                  HopperTextField(controller: _title!, label: 'Project title (optional)', hint: 'e.g. Lunch Break', onChanged: state.setShootTitle),
                  const SizedBox(height: 16),
                  if (!state.isApprenticePc) _ShootCodeBox(code: state.shootCode, onNew: state.newCode),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(borderRadius: rad(12), border: c.pro ? c.border() : Border.all(color: c.line, width: 2)),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      ExcludeSemantics(child: Icon(Icons.shield_outlined, size: 20, color: c.pro ? c.successInk : c.ink)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: 'No names needed. ', style: body(13, c.ink, weight: FontWeight.w700)),
                          TextSpan(text: 'Please don’t put anyone’s name in the title. Hopper doesn’t save who you are.', style: body(13, c.soft, height: 1.4)),
                        ])),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 20),
                ]),
              ),
            ),
            const SizedBox(width: 32),
            Expanded(
              flex: 6,
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('What did you film?', style: display(36, c.ink)),
                  const SizedBox(height: 14),
                  LayoutBuilder(builder: (context, box) {
                    final w = (box.maxWidth - 14) / 2;
                    return Wrap(spacing: 14, runSpacing: 14, children: [
                      for (final pr in state.enabledPresets)
                        SizedBox(width: w, child: _PresetTile(preset: pr, selected: state.preset == pr, onTap: () => state.setPreset(pr))),
                    ]);
                  }),
                ]),
              ),
            ),
          ]),
        ),
      ),
      Container(
        margin: const EdgeInsets.fromLTRB(40, 16, 40, 24),
        padding: const EdgeInsets.fromLTRB(22, 12, 12, 12),
        decoration: BoxDecoration(color: c.panel, borderRadius: rad(16), border: c.border(2)),
        child: Row(children: [
          ChunkyButton(label: 'Back', height: 56, onPressed: state.roomBack),
          const SizedBox(width: 18),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              MonoLabel(state.holding ? 'Kept on this computer for now' : 'Your footage will go to'),
              const SizedBox(height: 4),
              Text(
                blocker ??
                    (state.holding
                        ? 'The server is down. Hopper moves it there when it’s back. Keep the card until then.'
                        : '${state.settings.roomName} drive / ${state.shootRelative.replaceAll(RegExp(r'[\\/]'), ' / ')}'),
                maxLines: 2,
                style: mono(14, blocker != null ? c.danger : (state.holding ? c.warnInk : c.ink), weight: FontWeight.w500),
              ),
            ]),
          ),
          if (blocker != null && state.canHold) ...[
            const SizedBox(width: 18),
            ChunkyButton(
              label: 'Keep it here for now',
              icon: Icons.save_alt,
              height: 60,
              fontSize: 18,
              onPressed: state.keepHereForNow,
            ),
          ],
          const SizedBox(width: 18),
          Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            ChunkyButton(
              label: 'Copy + check',
              icon: Icons.arrow_forward,
              trailingIcon: true,
              kind: ButtonStyleKind.primary,
              height: blocker != null && c.pro ? 52 : 60,
              fontSize: 22,
              onPressed: blocker == null ? state.startRoomOffload : null,
            ),
            // Pro: say why it can't start, right under the button.
            if (blocker != null && c.pro) ...[
              const SizedBox(height: 4),
              Text('Can’t start yet: see the message on the left', style: body(12, c.muted)),
            ],
          ]),
        ]),
      ),
    ]);
  }
}

class _ProjectTile extends StatelessWidget {
  const _ProjectTile({required this.name});
  final String name;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final on = state.project == name;
    final (count, newest) = state.projectInfo(name);
    final meta = count == 0
        ? 'No shoots yet'
        : '$count shoot${count == 1 ? '' : 's'}${newest == null ? '' : ' · last one ${twoDigits(newest.day)}/${twoDigits(newest.month)}'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: c.panel,
        shape: RoundedRectangleBorder(borderRadius: rad(14), side: c.pro ? (on ? c.side(3) : c.side()) : BorderSide(color: on ? c.ink : c.line, width: 2)),
        child: InkWell(
          borderRadius: rad(14),
          onTap: () => state.setProject(name),
          child: AnimatedContainer(
            duration: Motion.d(context, 180),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: c.panel, 
              borderRadius: rad(14),
              boxShadow: on && !c.pro ? [BoxShadow(color: c.accent, offset: const Offset(4, 4))] : const [],
            ),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.tints[name.length % c.tints.length], borderRadius: rad(10), border: c.border(2)),
                child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: display(18, c.ink)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, overflow: TextOverflow.ellipsis, style: display(18, c.ink)),
                  Text(meta, style: body(13, c.muted)),
                ]),
              ),
              if (on) Icon(Icons.check_circle, color: c.ink),
            ]),
          ),
        ),
      ),
    );
  }
}

class _NewProject extends StatefulWidget {
  const _NewProject({required this.onCreate});
  final ValueChanged<String> onCreate;
  @override
  State<_NewProject> createState() => _NewProjectState();
}

class _NewProjectState extends State<_NewProject> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: BoxDecoration(borderRadius: rad(12), border: c.pro ? c.border() : Border.all(color: c.line, width: 2)),
      child: Row(children: [
        Text('+', style: display(22, c.muted)),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: _c,
            style: body(15, c.ink, weight: FontWeight.w500),
            decoration: InputDecoration(border: InputBorder.none, hintText: 'New project, e.g. Riverside Café advert', hintStyle: body(15, c.muted)),
            onSubmitted: (v) {
              widget.onCreate(v);
              _c.clear();
            },
          ),
        ),
        ChunkyButton(
          label: 'Start project',
          height: 40,
          kind: ButtonStyleKind.dark,
          onPressed: () {
            widget.onCreate(_c.text);
            _c.clear();
          },
        ),
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    if (c.pro) {
      // Pro: slim chips, the same height as the tabs above.
      return Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? c.accentSoft : c.panel,
          shape: RoundedRectangleBorder(borderRadius: rad(10), side: BorderSide(color: selected ? c.accent : c.edge)),
          child: InkWell(
            borderRadius: rad(10),
            onTap: onTap,
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(widthFactor: 1, child: Text(label, style: body(14, c.ink, weight: selected ? FontWeight.w700 : FontWeight.w500))),
            ),
          ),
        ),
      );
    }
    return Material(
      color: selected ? c.ink : c.panel,
      shape: StadiumBorder(side: BorderSide(color: selected ? c.ink : c.line, width: 2)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Center(widthFactor: 1, child: Text(label, style: body(14, selected ? c.inkOnInk : c.ink, weight: FontWeight.w600))),
        ),
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({required this.preset, required this.selected, required this.onTap});
  final Preset preset;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Material(
      color: c.panel,
      shape: RoundedRectangleBorder(borderRadius: rad(14), side: c.pro ? (selected ? c.side(3) : c.side()) : BorderSide(color: selected ? c.ink : c.line, width: 2)),
      child: InkWell(
        borderRadius: rad(14),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 104),
          decoration: selected
              ? BoxDecoration(color: c.panel, borderRadius: rad(14), boxShadow: [BoxShadow(color: c.shadow, offset: const Offset(4, 4))])
              : null,
          padding: const EdgeInsets.all(16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: selected ? c.accent : c.bg,
                borderRadius: rad(12),
                border: c.border(2),
              ),
              child: Icon(preset.icon, color: c.ink),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(preset.label, style: display(20, c.ink)),
                const SizedBox(height: 3),
                Text(preset.description, style: body(13, c.soft, height: 1.35)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The shoot code, big. Classic: a dark slab. Pro: the Pro panel colour with a
/// thin orange outline, so it matches the rest of Pro.
class _ShootCodeBox extends StatelessWidget {
  const _ShootCodeBox({required this.code, this.onNew});
  final String code;
  final VoidCallback? onNew;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final k = c.pro ? c : HopperColors.dark;
    return Semantics(
      container: true,
      label: 'Your shoot code: ${code.replaceAll('-', ' ')}',
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
        decoration: BoxDecoration(
          color: c.pro ? c.panel : k.bg,
          borderRadius: rad(16),
          border: c.pro ? Border.all(color: c.accent) : null,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ExcludeSemantics(
            child: c.pro
                ? Text('Your shoot code', style: body(12.5, k.muted, weight: FontWeight.w600))
                : Text('YOUR SHOOT CODE', style: mono(12, k.muted, weight: FontWeight.w600, letterSpacing: 1)),
          ),
          const SizedBox(height: 2),
          ExcludeSemantics(child: Text(code, style: display(40, k.accent, height: 1.1))),
          const SizedBox(height: 4),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: ExcludeSemantics(
                child: Text('Take a photo of this. It’s how you (and staff) find your footage.', style: body(13, k.soft)),
              ),
            ),
            if (onNew != null) ...[
              const SizedBox(width: 12),
              TextButton(onPressed: onNew, child: Text('New code', style: body(14, k.ink, weight: FontWeight.w600))),
            ],
          ]),
        ]),
      ),
    );
  }
}
