import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/app_state.dart';
import '../core/i18n.dart';
import '../core/port_scan.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class PortScanScreen extends StatefulWidget {
  const PortScanScreen({super.key});
  @override
  State<PortScanScreen> createState() => _PortScanScreenState();
}

class _PortScanScreenState extends State<PortScanScreen> {
  final _host = TextEditingController();
  final _ports = TextEditingController(text: '1-65535');
  bool _running = false;
  int _token = 0;
  int _done = 0, _total = 0;
  final Map<int, int> _open = {}; // port -> ms
  final Stopwatch _clock = Stopwatch();
  Timer? _tick;
  String? _hint, _target;
  List<ResultRow> _rows = [];

  Future<void> _start() async {
    final lang = context.read<AppState>().lang;
    final host = _host.text.trim();
    final ports = parsePorts(_ports.text);
    if (host.isEmpty) { setState(() => _hint = t(lang, 'portscan.needHost')); return; }
    if (ports == null) { setState(() => _hint = t(lang, 'portscan.badPorts')); return; }
    final state = context.read<AppState>();
    final tk = ++_token;
    setState(() { _running = true; _hint = null; _rows = []; _open.clear(); _done = 0; _total = ports.length; _target = host; });

    InternetAddress addr;
    try {
      addr = InternetAddress.tryParse(host) ?? (await InternetAddress.lookup(host)).first;
    } catch (_) {
      if (tk == _token && mounted) setState(() { _running = false; _total = 0; _hint = t(lang, 'portscan.noResolve'); });
      return;
    }
    _clock..reset()..start();
    // One repaint every 200 ms instead of one per port.
    _tick = Timer.periodic(const Duration(milliseconds: 200), (_) { if (mounted) setState(() {}); });
    final ping = await state.agent.get('/api/ping', {'host': addr.address, 'timeout': '1000'});
    if (tk != _token || !mounted) return;
    await scanPorts(addr, ports,
        timeout: scanTimeout(ping['ok'] == true ? ping['ms'] as num? : null),
        cancelled: () => tk != _token || !mounted,
        onOpen: (p, ms) => _open[p] = ms,
        onDone: () => _done++);
    if (tk != _token || !mounted) return;
    _finish();
    state.logHistory('portscan', '$host · ${_open.length} open / $_total');
  }

  void _finish() {
    _tick?.cancel();
    _clock.stop();
    final ports = _open.keys.toList()..sort();
    setState(() {
      _running = false;
      _rows = [for (final p in ports) ResultRow(['$p', kPortService[p] ?? '—', 'open', '${_open[p]} ms'])];
    });
  }

  void _stop() {
    _token++;
    _finish();
  }

  @override
  void dispose() {
    _token++;
    _tick?.cancel();
    super.dispose();
  }

  StatusKind get _kind {
    if (_running) return StatusKind.busy;
    if (_total == 0) return StatusKind.idle;
    return _open.isNotEmpty ? StatusKind.ok : StatusKind.error;
  }

  String _statusText(String lang) {
    if (_total == 0) return '';
    if (_running) return tf(lang, 'portscan.scanning', [_target ?? '', '$_done', '$_total']);
    final stopped = _done < _total ? ' (${t(lang, 'portscan.stopped')})' : '';
    return _open.isEmpty
        ? tf(lang, 'portscan.noneOpen', [_target ?? '', '$_done']) + stopped
        : tf(lang, 'portscan.summary', [_target ?? '', '${_open.length}', '$_done']) + stopped;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final lang = state.lang;
    final c = AppTheme(state.themeId).c;
    final pct = _total == 0 ? 0.0 : _done / _total;
    final secs = _clock.elapsed.inMilliseconds / 1000;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(26),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(flex: 3, child: LabeledField(label: t(lang, 'field.target'), controller: _host, c: c, hint: '192.168.1.1', onSubmitted: (_) => _running ? null : _start())),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: LabeledField(label: t(lang, 'portscan.ports'), controller: _ports, c: c, hint: '1-65535')),
          const SizedBox(width: 10),
          PrimaryButton(label: _running ? t(lang, 'action.stop') : t(lang, 'action.scan'), running: _running, onPressed: _running ? _stop : _start, c: c),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_hint ?? t(lang, 'portscan.note'), style: TextStyle(color: _hint != null ? c.alarm : c.inkFaint, fontSize: 12)),
        ),
        const SizedBox(height: 16),
        StatusLine(kind: _kind, text: _statusText(lang), c: c),
        if (_total > 0) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: pct, minHeight: 6, backgroundColor: c.lineSoft, color: c.accent),
          ),
        ],
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 4, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.9,
          children: [
            StatCell(t(lang, 'portscan.open'), '${_open.length}', c, valueColor: c.ok),
            StatCell(t(lang, 'portscan.scanned'), '$_done / $_total', c),
            StatCell(t(lang, 'sweep.progress'), _total == 0 ? '—' : '${(pct * 100).floor()}%', c),
            StatCell(t(lang, 'portscan.elapsed'), _total == 0 ? '—' : '${secs.toStringAsFixed(1)} s', c),
          ],
        ),
        const SizedBox(height: 16),
        if (_running)
          Text(t(lang, 'portscan.wait'), style: TextStyle(color: c.inkFaint, fontSize: 12))
        else if (_total > 0)
          ResultTable(title: t(lang, 'portscan.result'), c: c, rows: _rows),
      ]),
    );
  }
}
