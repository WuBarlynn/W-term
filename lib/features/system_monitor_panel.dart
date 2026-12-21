import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/errors.dart';
import '../app/font_catalog.dart';
import '../app/system_metrics.dart';
import '../src/rust/api/client.dart' as native;

class SystemMonitorPanel extends StatefulWidget {
  final String connectionId;
  final String title;
  final bool active;
  const SystemMonitorPanel({
    super.key,
    required this.connectionId,
    required this.title,
    this.active = true,
  });

  @override
  State<SystemMonitorPanel> createState() => _SystemMonitorPanelState();
}

class _SystemMonitorPanelState extends State<SystemMonitorPanel> {
  static const _metricsCommand =
      "sh -c 'head -1 /proc/stat; grep -E \"^(MemTotal|MemAvailable|MemFree|Buffers|Cached):\" /proc/meminfo; "
      "cat /proc/loadavg 2>/dev/null || sysctl -n vm.loadavg 2>/dev/null; "
      "df -P / 2>/dev/null | tail -1; cat /proc/net/dev 2>/dev/null'";
  static const _processCommand =
      "sh -c 'ps -eo pid,comm,%cpu,%mem --sort=-%cpu 2>/dev/null | head -10'";
  static const _dockerListCommand =
      "sh -c 'docker ps --format \"{{.Names}}\\t{{.Image}}\\t{{.Status}}\" 2>/dev/null | head -20'";
  static const _dockerStatsCommand =
      "sh -c 'docker stats --no-stream --format \"{{.Name}}\\t{{.CPUPerc}}\\t{{.MemUsage}}\\t{{.MemPerc}}\" 2>/dev/null | head -20'";

  final samples = <MonitorSample>[];
  final latencies = <int>[];
  ProcSnapshot? _lastProc;
  NetworkCounters? _lastNetwork;
  DateTime? _lastNetworkAt;
  HostMetrics? host;
  List<ProcessUsage> processes = const [];
  List<DockerContainerInfo> containers = const [];
  String networkText = '';
  String? error;
  bool loading = true, _sampling = false;
  Timer? _timer;
  DateTime? updatedAt;

  @override
  void initState() {
    super.initState();
    _restartTimer();
    unawaited(_sample());
  }

  @override
  void didUpdateWidget(covariant SystemMonitorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connectionId != widget.connectionId) {
      samples.clear();
      latencies.clear();
      _lastProc = null;
      _lastNetwork = null;
      _lastNetworkAt = null;
      host = null;
      processes = const [];
      containers = const [];
      networkText = '';
      error = null;
      loading = true;
      updatedAt = null;
      _restartTimer();
      if (widget.active) unawaited(_sample());
    } else if (oldWidget.active != widget.active) {
      _restartTimer();
      if (widget.active) unawaited(_sample());
    }
  }

  void _restartTimer() {
    _timer?.cancel();
    if (!widget.active) return;
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (widget.active) unawaited(_sample());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<String?> _run(String command) async {
    try {
      return await native.runCommand(
        connectionId: widget.connectionId,
        command: command,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _sample() async {
    if (_sampling || !widget.active || !mounted) return;
    _sampling = true;
    final errors = <String>[];
    try {
      final watch = Stopwatch()..start();
      final raw = await _run(_metricsCommand);
      watch.stop();
      if (raw != null) latencies.add(watch.elapsedMilliseconds);
      if (!mounted) return;
      final now = DateTime.now();
      final snapshot = raw == null ? null : ProcSnapshot.parse(raw);
      final nextHost = raw == null ? null : HostMetrics.parse(raw);
      final networkCounters = raw == null ? null : NetworkCounters.parse(raw);
      String? nextNetwork;
      if (networkCounters != null && _lastNetwork != null && _lastNetworkAt != null) {
        nextNetwork = networkCounters.ratesSince(
          _lastNetwork!,
          now.difference(_lastNetworkAt!),
        );
      }
      if (networkCounters != null) {
        _lastNetwork = networkCounters;
        _lastNetworkAt = now;
      }
      final topRaw = await _run(_processCommand);
      final nextProcesses = topRaw == null
          ? processes
          : parseProcessUsage(topRaw);
      final dockerRaw = await _run(_dockerListCommand);
      List<DockerContainerInfo> nextContainers = const [];
      if (dockerRaw != null && dockerRaw.trim().isNotEmpty) {
        final stats = await _run(_dockerStatsCommand);
        nextContainers = parseDockerContainers(
          dockerRaw,
          statsOutput: stats ?? '',
        );
      }
      if (!mounted) return;
      if (raw == null && topRaw == null && dockerRaw == null) {
        errors.add('无法通过独立 SSH 通道读取监控数据');
      }
      setState(() {
        loading = false;
        error = errors.isEmpty ? null : errors.join('\n');
        updatedAt = now;
        if (raw != null) {
          if (latencies.length > 30) {
            latencies.removeRange(0, latencies.length - 30);
          }
          host = nextHost ?? host;
          if (snapshot != null) {
            samples.add(
              MonitorSample(
                at: now,
                cpuPercent: cpuUsageBetween(_lastProc, snapshot),
                memoryPercent: snapshot.memoryUsedPercent,
              ),
            );
            if (samples.length > 40) samples.removeAt(0);
            _lastProc = snapshot;
          }
          if (nextNetwork != null) networkText = nextNetwork;
        }
        processes = nextProcesses;
        containers = nextContainers;
      });
    } finally {
      _sampling = false;
    }
  }

  Future<void> _copyPid() async {
    final controller = TextEditingController();
    final pid = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('复制 PID'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'PID'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('复制'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), controller.dispose);
    final value = pid?.trim() ?? '';
    if (!RegExp(r'^[1-9][0-9]{0,9}$').hasMatch(value)) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('PID 已复制')));
    }
  }

  Future<void> _killProcess() async {
    final controller = TextEditingController();
    final pid = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('结束远端进程'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'PID',
            helperText: '会先发送 SIGTERM；请确认 PID 对应预期进程',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('下一步'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), controller.dispose);
    final value = pid?.trim() ?? '';
    if (!RegExp(r'^[1-9][0-9]{0,9}$').hasMatch(value) || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('向 PID $value 发送 SIGTERM？'),
        content: const Text('进程可能不会立即退出，也可能影响正在运行的服务。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('结束进程'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await native.runCommand(
        connectionId: widget.connectionId,
        command: 'kill -TERM $value',
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已发送 SIGTERM')));
        unawaited(_sample());
      }
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    }
  }

  Future<void> _dockerAction(String name, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(action == 'stop' ? '停止 Docker 容器' : '重启 Docker 容器'),
        content: Text(
          action == 'stop'
              ? '会立即停止容器 $name，可能中断正在运行的服务。'
              : '会重启容器 $name；短时服务不可用。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action == 'stop' ? '停止' : '重启'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await native.runCommand(
        connectionId: widget.connectionId,
        command: "sh -c 'docker $action -- $name'",
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(action == 'stop' ? '已发送停止请求' : '已发送重启请求')),
        );
        unawaited(_sample());
      }
    } catch (e) {
      if (mounted) setState(() => error = userFacingError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final last = samples.isEmpty ? null : samples.last;
    final latency = latencies.isEmpty ? null : latencies.last;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 4),
          child: Row(
            children: [
              Icon(Icons.monitor_heart_outlined, size: 17, color: colors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      updatedAt == null
                          ? '每 5 秒自动刷新'
                          : '每 5 秒刷新 · 更新于 ${_timeText(updatedAt!)}',
                      style: TextStyle(
                        fontSize: 10,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '刷新监控',
                visualDensity: VisualDensity.compact,
                onPressed: _sampling ? null : () => unawaited(_sample()),
                icon: const Icon(Icons.refresh, size: 18),
              ),
            ],
          ),
        ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
                  children: [
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          error!,
                          style: TextStyle(fontSize: 11, color: colors.error),
                        ),
                      ),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final width = (constraints.maxWidth - 8) / 2;
                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _metricCard(
                              context,
                              width: width,
                              icon: Icons.memory,
                              label: 'CPU',
                              value: formatPercent(last?.cpuPercent),
                              color: const Color(0xff4fd1c5),
                              progress: last?.cpuPercent,
                            ),
                            _metricCard(
                              context,
                              width: width,
                              icon: Icons.storage,
                              label: '内存',
                              value: formatPercent(last?.memoryPercent),
                              color: const Color(0xff7aa2f7),
                              progress: last?.memoryPercent,
                            ),
                            _metricCard(
                              context,
                              width: width,
                              icon: Icons.speed,
                              label: '负载 1m',
                              value: host?.load1?.toStringAsFixed(2) ?? '—',
                              color: const Color(0xffffb86b),
                            ),
                            _metricCard(
                              context,
                              width: width,
                              icon: Icons.sd_storage_outlined,
                              label: '根分区',
                              value: host?.diskUsedPercent == null
                                  ? '—'
                                  : '${host!.diskUsedPercent}%',
                              color: const Color(0xffc792ea),
                              progress: host?.diskUsedPercent?.toDouble(),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    _card(
                      context,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.show_chart_rounded, size: 15),
                              const SizedBox(width: 6),
                              const Text(
                                '实时占用',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                'SSH ${latency == null ? '—' : '$latency ms'}',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 72,
                            child: CustomPaint(
                              painter: _MonitorLinePainter(
                                cpu: [for (final s in samples) s.cpuPercent],
                                memory: [
                                  for (final s in samples) s.memoryPercent,
                                ],
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              _legend(context, 'CPU', const Color(0xff4fd1c5)),
                              const SizedBox(width: 12),
                              _legend(context, '内存', const Color(0xff7aa2f7)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (networkText.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _card(
                        context,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.swap_vert_rounded, size: 15),
                                SizedBox(width: 6),
                                Text(
                                  '网卡流量',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            SelectableText(
                              networkText,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontFamilyFallback: monoFontFallback,
                                fontSize: 11,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    _card(
                      context,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.list_alt_rounded, size: 15),
                              const SizedBox(width: 6),
                              const Text(
                                'Top 进程',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                tooltip: '复制 PID',
                                visualDensity: VisualDensity.compact,
                                onPressed: _copyPid,
                                icon: const Icon(Icons.copy, size: 15),
                              ),
                              IconButton(
                                tooltip: '结束 PID',
                                visualDensity: VisualDensity.compact,
                                onPressed: _killProcess,
                                icon: const Icon(
                                  Icons.stop_circle_outlined,
                                  size: 16,
                                ),
                              ),
                            ],
                          ),
                          if (processes.isEmpty)
                            Text(
                              '暂无进程数据（远端可能不是 Linux 或缺少 ps）',
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.onSurfaceVariant,
                              ),
                            )
                          else
                            for (final process in processes)
                              _processRow(context, process),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    _card(
                      context,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.inventory_2_outlined, size: 15),
                              const SizedBox(width: 6),
                              const Text(
                                'Docker 容器',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                processes.isEmpty && containers.isEmpty
                                    ? '每 5 秒刷新'
                                    : '${containers.length} 个',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (containers.isEmpty)
                            Text(
                              '未检测到运行中的 Docker 容器（或远端未安装 Docker）',
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.onSurfaceVariant,
                              ),
                            )
                          else
                            for (final container in containers)
                              _containerRow(context, container),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '监控通过独立 SSH 通道执行只读命令；停止/重启容器与结束进程需要确认。',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  static String _timeText(DateTime value) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(value.hour)}:${two(value.minute)}:${two(value.second)}';
  }

  Widget _card(BuildContext context, {required Widget child}) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .55)),
      ),
      child: child,
    );
  }

  Widget _legend(BuildContext context, String label, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 4),
      Text(
        label,
        style: TextStyle(
          fontSize: 10,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ],
  );

  Widget _metricCard(
    BuildContext context, {
    required double width,
    required IconData icon,
    required String label,
    required String value,
    required Color color,
    double? progress,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: math.max(90, width),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: (progress / 100).clamp(0.0, 1.0),
                minHeight: 4,
                backgroundColor: colors.surfaceContainerHighest,
                color: color,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _processRow(BuildContext context, ProcessUsage process) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 54,
            child: Text(
              '${process.pid}',
              style: TextStyle(
                fontSize: 10.5,
                color: colors.onSurfaceVariant,
                fontFamily: 'monospace',
                fontFamilyFallback: monoFontFallback,
              ),
            ),
          ),
          Expanded(
            child: Text(
              process.command,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontFamily: 'monospace',
                fontFamilyFallback: monoFontFallback,
              ),
            ),
          ),
          const SizedBox(width: 6),
          _chip('${process.cpu.toStringAsFixed(1)}%', colors.primary),
          const SizedBox(width: 4),
          _chip('${process.mem.toStringAsFixed(1)}%', colors.tertiary),
        ],
      ),
    );
  }

  Widget _containerRow(BuildContext context, DockerContainerInfo container) {
    final colors = Theme.of(context).colorScheme;
    final running = container.status.toLowerCase().startsWith('up');
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(8, 7, 4, 7),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: .4),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: running ? colors.primary : colors.error,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  container.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  container.image,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  container.status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: running ? colors.primary : colors.error,
                  ),
                ),
                if (container.cpu.isNotEmpty || container.memoryUsage.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'CPU ${container.cpu.isEmpty ? '—' : container.cpu} · 内存 ${container.memoryUsage.isEmpty ? '—' : container.memoryUsage}'
                      '${container.memoryPercent.isEmpty ? '' : ' (${container.memoryPercent})'}',
                      style: const TextStyle(fontSize: 10),
                    ),
                  ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: '容器操作',
            padding: EdgeInsets.zero,
            iconSize: 16,
            onSelected: (action) =>
                unawaited(_dockerAction(container.name, action)),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'restart', child: Text('重启容器')),
              PopupMenuItem(value: 'stop', child: Text('停止容器')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: color),
    ),
  );
}

class _MonitorLinePainter extends CustomPainter {
  final List<double?> cpu, memory;
  const _MonitorLinePainter({required this.cpu, required this.memory});

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = const Color(0x18ffffff)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    void draw(List<double?> values, Color color) {
      if (values.isEmpty) return;
      final line = Paint()
        ..color = color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      final fill = Paint()
        ..color = color.withValues(alpha: .14)
        ..style = PaintingStyle.fill;
      final path = Path();
      final area = Path();
      var started = false;
      for (var i = 0; i < values.length; i++) {
        final value = values[i];
        if (value == null) {
          started = false;
          continue;
        }
        final x = values.length == 1
            ? size.width / 2
            : i * size.width / (values.length - 1);
        final y = size.height - (value.clamp(0, 100) / 100) * size.height;
        if (!started) {
          path.moveTo(x, y);
          area.moveTo(x, size.height);
          area.lineTo(x, y);
          started = true;
        } else {
          path.lineTo(x, y);
          area.lineTo(x, y);
        }
      }
      if (started) {
        area.lineTo(size.width, size.height);
        area.close();
        canvas.drawPath(area, fill);
        canvas.drawPath(path, line);
      }
    }

    draw(cpu, const Color(0xff4fd1c5));
    draw(memory, const Color(0xff7aa2f7));
  }

  @override
  bool shouldRepaint(covariant _MonitorLinePainter oldDelegate) =>
      oldDelegate.cpu != cpu || oldDelegate.memory != memory;
}
