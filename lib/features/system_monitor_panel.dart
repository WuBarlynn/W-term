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
  final Future<String> Function(String command)? executor;
  const SystemMonitorPanel({
    super.key,
    required this.connectionId,
    required this.title,
    this.active = true,
    this.executor,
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
      "sh -c 'ps -eo pid,comm,%cpu,%mem --sort=-%cpu 2>/dev/null | head -11'";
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
  List<NetworkRate> networkRates = const [];
  String? _metricsError, _processesError, _dockerError, _actionError;
  bool _sampling = false, _metricsLoaded = false;
  bool _processesLoaded = false, _containersLoaded = false;
  int? hoverIndex;
  Timer? _timer;
  DateTime? updatedAt;
  int _generation = 0;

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
      _generation++;
      _sampling = false;
      samples.clear();
      latencies.clear();
      _lastProc = null;
      _lastNetwork = null;
      _lastNetworkAt = null;
      host = null;
      processes = const [];
      containers = const [];
      networkRates = const [];
      _metricsError = null;
      _processesError = null;
      _dockerError = null;
      _actionError = null;
      _metricsLoaded = false;
      _processesLoaded = false;
      _containersLoaded = false;
      hoverIndex = null;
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
      final executor = widget.executor;
      if (executor != null) return await executor(command);
      return await native.runCommand(
        connectionId: widget.connectionId,
        command: command,
      );
    } catch (_) {
      return null;
    }
  }

  List<String> get _errors => [
    ?_metricsError,
    ?_processesError,
    ?_dockerError,
    ?_actionError,
  ];

  Future<void> _sample() async {
    if (_sampling || !widget.active || !mounted) return;
    final generation = _generation;
    final connectionId = widget.connectionId;
    _sampling = true;
    try {
      await Future.wait([
        _sampleMetrics(generation, connectionId),
        _sampleProcesses(generation, connectionId),
        _sampleDocker(generation, connectionId),
      ]);
    } finally {
      if (generation == _generation) _sampling = false;
      if (mounted && generation == _generation) setState(() {});
    }
  }

  bool _ownsSample(int generation, String connectionId) =>
      mounted &&
      generation == _generation &&
      connectionId == widget.connectionId;

  Future<void> _sampleMetrics(int generation, String connectionId) async {
    final watch = Stopwatch()..start();
    final raw = await _run(_metricsCommand);
    watch.stop();
    if (!_ownsSample(generation, connectionId)) return;
    if (raw == null) {
      setState(() {
        _metricsLoaded = true;
        _metricsError = '无法读取主机监控';
      });
      return;
    }
    final now = DateTime.now();
    final snapshot = ProcSnapshot.parse(raw);
    final nextHost = HostMetrics.parse(raw);
    final counters = NetworkCounters.parse(raw);
    List<NetworkRate>? nextRates;
    final lastNetwork = _lastNetwork;
    final lastNetworkAt = _lastNetworkAt;
    if (lastNetwork != null && lastNetworkAt != null) {
      nextRates = counters.ratesSinceList(
        lastNetwork,
        now.difference(lastNetworkAt),
        includeIdle: true,
      );
    }
    setState(() {
      _metricsLoaded = true;
      _metricsError = snapshot == null && nextHost == null ? '无法解析监控数据' : null;
      updatedAt = now;
      latencies.add(watch.elapsedMilliseconds);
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
      _lastNetwork = counters;
      _lastNetworkAt = now;
      if (nextRates != null) networkRates = nextRates;
      if (hoverIndex != null && hoverIndex! >= samples.length) {
        hoverIndex = samples.isEmpty ? null : samples.length - 1;
      }
    });
  }

  Future<void> _sampleProcesses(int generation, String connectionId) async {
    final topRaw = await _run(_processCommand);
    if (!_ownsSample(generation, connectionId)) return;
    setState(() {
      _processesLoaded = true;
      _processesError = topRaw == null ? '无法读取进程列表' : null;
      if (topRaw != null) processes = parseProcessUsage(topRaw);
      updatedAt = DateTime.now();
    });
  }

  Future<void> _sampleDocker(int generation, String connectionId) async {
    final dockerRaw = await _run(_dockerListCommand);
    if (!_ownsSample(generation, connectionId)) return;
    if (dockerRaw == null) {
      setState(() {
        _containersLoaded = true;
        _dockerError = '无法读取容器列表';
      });
      return;
    }
    if (dockerRaw.trim().isEmpty) {
      setState(() {
        containers = const [];
        _containersLoaded = true;
        _dockerError = null;
        updatedAt = DateTime.now();
      });
      return;
    }
    setState(() {
      containers = parseDockerContainers(dockerRaw);
      _containersLoaded = true;
      _dockerError = null;
      updatedAt = DateTime.now();
    });
    final stats = await _run(_dockerStatsCommand);
    if (!_ownsSample(generation, connectionId) || stats == null) return;
    setState(() {
      containers = parseDockerContainers(dockerRaw, statsOutput: stats);
      updatedAt = DateTime.now();
    });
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
    final generation = _generation;
    final connectionId = widget.connectionId;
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
    if (!_ownsSample(generation, connectionId)) {
      if (mounted) {
        setState(() => _actionError = '目标连接已变化，未结束进程');
      }
      return;
    }
    try {
      await native.runCommand(
        connectionId: connectionId,
        command: 'kill -TERM $value',
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已发送 SIGTERM')));
        unawaited(_sample());
      }
    } catch (e) {
      if (mounted) {
        setState(() => _actionError = userFacingError(e));
      }
    }
  }

  Future<void> _dockerAction(String name, String action) async {
    final generation = _generation;
    final connectionId = widget.connectionId;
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
    if (!_ownsSample(generation, connectionId)) {
      setState(() => _actionError = '目标连接已变化，未操作容器');
      return;
    }
    try {
      await native.runCommand(
        connectionId: connectionId,
        command: "sh -c 'docker $action -- $name'",
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(action == 'stop' ? '已发送停止请求' : '已发送重启请求')),
        );
        unawaited(_sample());
      }
    } catch (e) {
      if (mounted) {
        setState(() => _actionError = userFacingError(e));
      }
    }
  }

  void _updateHover(double dx, double width) {
    if (samples.isEmpty || width <= 0) return;
    final index = samples.length == 1
        ? 0
        : (dx / width * (samples.length - 1)).round().clamp(
            0,
            samples.length - 1,
          );
    if (index != hoverIndex) setState(() => hoverIndex = index);
  }

  Widget _axisLabel(BuildContext context, String label) => Text(
    label,
    textAlign: TextAlign.right,
    style: TextStyle(
      fontSize: 8.5,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  Widget _chart(BuildContext context, MonitorSample? last) {
    final cpuValues = [for (final sample in samples) sample.cpuPercent];
    final memoryValues = [for (final sample in samples) sample.memoryPercent];
    return SizedBox(
      height: 96,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 30,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _axisLabel(context, '100%'),
                _axisLabel(context, '50%'),
                _axisLabel(context, '0%'),
              ],
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return MouseRegion(
                  key: const ValueKey('monitor-chart-area'),
                  onHover: (event) =>
                      _updateHover(event.localPosition.dx, width),
                  onExit: (_) {
                    if (hoverIndex != null) setState(() => hoverIndex = null);
                  },
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _MonitorLinePainter(
                            cpu: cpuValues,
                            memory: memoryValues,
                            hoverIndex: hoverIndex,
                          ),
                        ),
                      ),
                      if (hoverIndex != null && hoverIndex! < samples.length)
                        Align(
                          alignment: hoverIndex! >= samples.length / 2
                              ? Alignment.topLeft
                              : Alignment.topRight,
                          child: _chartTooltip(context, samples[hoverIndex!]),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _chartTooltip(BuildContext context, MonitorSample sample) {
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Container(
        key: const ValueKey('monitor-chart-tooltip'),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: .96),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: .65),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _timeText(sample.at),
              style: TextStyle(fontSize: 9.5, color: colors.onSurfaceVariant),
            ),
            Text(
              'CPU ${formatPercent(sample.cpuPercent)}',
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: Color(0xff4fd1c5),
              ),
            ),
            Text(
              '内存 ${formatPercent(sample.memoryPercent)}',
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: Color(0xff7aa2f7),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _networkHeader(BuildContext context) {
    final style = TextStyle(
      fontSize: 10,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Row(
      children: [
        Expanded(flex: 4, child: Text('接口', style: style)),
        Expanded(
          flex: 3,
          child: Text('↓ 下行', textAlign: TextAlign.right, style: style),
        ),
        Expanded(
          flex: 3,
          child: Text('↑ 上行', textAlign: TextAlign.right, style: style),
        ),
      ],
    );
  }

  Widget _networkRow(BuildContext context, NetworkRate rate) {
    const style = TextStyle(
      fontFamily: 'monospace',
      fontFamilyFallback: monoFontFallback,
      fontSize: 11,
    );
    return Padding(
      key: ValueKey('network-rate-${rate.name}'),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(
              rate.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(rate.rx, textAlign: TextAlign.right, style: style),
          ),
          Expanded(
            flex: 3,
            child: Text(rate.tx, textAlign: TextAlign.right, style: style),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final last = samples.isEmpty ? null : samples.last;
    final latency = latencies.isEmpty ? null : latencies.last;
    final errors = _errors;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 4),
          child: Row(
            children: [
              Icon(
                Icons.monitor_heart_outlined,
                size: 17,
                color: colors.primary,
              ),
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
                          ? '每 5 秒刷新'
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
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
            children: [
              if (errors.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    errors.join('\n'),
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
                    _chart(context, last),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        _legend(
                          context,
                          'CPU ${formatPercent(last?.cpuPercent)}',
                          const Color(0xff4fd1c5),
                        ),
                        const SizedBox(width: 12),
                        _legend(
                          context,
                          '内存 ${formatPercent(last?.memoryPercent)}',
                          const Color(0xff7aa2f7),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _card(
                context,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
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
                    if (networkRates.isEmpty)
                      Text(
                        _metricsLoaded ? '暂无流量数据' : '加载中…',
                        style: TextStyle(
                          fontSize: 11,
                          color: colors.onSurfaceVariant,
                        ),
                      )
                    else ...[
                      _networkHeader(context),
                      const SizedBox(height: 2),
                      const Divider(height: 1),
                      const SizedBox(height: 2),
                      for (final rate in networkRates)
                        _networkRow(context, rate),
                    ],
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
                        _processesLoaded ? '暂无进程数据' : '加载中…',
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
                          _containersLoaded ? '${containers.length} 个' : '加载中…',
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
                        _containersLoaded ? '暂无 Docker 容器' : '加载中…',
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
                if (container.cpu.isNotEmpty ||
                    container.memoryUsage.isNotEmpty)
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
      style: TextStyle(
        fontSize: 9.5,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    ),
  );
}

class _MonitorLinePainter extends CustomPainter {
  final List<double?> cpu, memory;
  final int? hoverIndex;
  const _MonitorLinePainter({
    required this.cpu,
    required this.memory,
    this.hoverIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = const Color(0x22000000)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    double xFor(int index, int count) =>
        count == 1 ? size.width / 2 : index * size.width / (count - 1);
    void draw(List<double?> values, Color color, List<Offset> points) {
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
        final x = xFor(i, values.length);
        final y = size.height - (value.clamp(0, 100) / 100) * size.height;
        points.add(Offset(x, y));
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

    final cpuPoints = <Offset>[];
    final memoryPoints = <Offset>[];
    draw(cpu, const Color(0xff4fd1c5), cpuPoints);
    draw(memory, const Color(0xff7aa2f7), memoryPoints);
    final hover = hoverIndex;
    if (hover != null && hover >= 0 && hover < cpu.length) {
      final x = xFor(hover, cpu.length);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = const Color(0x667aa2f7)
          ..strokeWidth = 1,
      );
      void dot(List<double?> values, List<Offset> points, Color color) {
        final value = values[hover];
        if (value == null) return;
        final y = size.height - (value.clamp(0, 100) / 100) * size.height;
        canvas.drawCircle(Offset(x, y), 3.2, Paint()..color = color);
        canvas.drawCircle(
          Offset(x, y),
          1.4,
          Paint()..color = const Color(0xffffffff),
        );
      }

      dot(cpu, cpuPoints, const Color(0xff4fd1c5));
      dot(memory, memoryPoints, const Color(0xff7aa2f7));
    }
  }

  @override
  bool shouldRepaint(covariant _MonitorLinePainter oldDelegate) =>
      oldDelegate.cpu != cpu ||
      oldDelegate.memory != memory ||
      oldDelegate.hoverIndex != hoverIndex;
}
