import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:home_widget/home_widget.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'src/metapi_client.dart';
import 'src/server_address.dart';

void main() => runApp(const MetapiMApp());

class MetapiMApp extends StatelessWidget {
  const MetapiMApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'MetapiM', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xff359792), useMaterial3: true),
    darkTheme: ThemeData(colorSchemeSeed: const Color(0xff359792), brightness: Brightness.dark, useMaterial3: true),
    home: const ConnectionScreen(),
  );
}

class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({super.key});
  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  static const storage = FlutterSecureStorage();
  final address = TextEditingController();
  final password = TextEditingController();
  final internalAddress = TextEditingController();
  bool busy = false;
  bool restoring = true;
  String? error;
  @override
  void initState() { super.initState(); unawaited(restore()); }
  Future<void> restore() async {
    try {
      final raw = await storage.read(key: 'metapim.session');
      if (raw != null && mounted) {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        address.text = data['server'] as String;
        password.text = data['token'] as String;
        internalAddress.text = await storage.read(key: 'metapim.internalServer') ?? '';
        final server = ServerAddress.parse(address.text);
        final token = password.text;
        final internal = internalAddress.text.trim().isEmpty ? null : ServerAddress.parse(internalAddress.text);
        await selectReachableServer(server, internal, token);
        if (mounted) {
          await Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ServerScreen(server: server, token: token, internalAddress: internal)));

          password.clear();
        }
      }
    } catch (_) { error = '无法读取已保存连接，请重新登录'; }
    if (mounted) setState(() => restoring = false);
  }
  Future<ServerAddress> selectReachableServer(ServerAddress publicServer, ServerAddress? internalServer, String token) async {
    if (internalServer != null) {
      final internalClient = MetapiClient(server: internalServer, token: token);
      try {
        await internalClient.validate().timeout(const Duration(seconds: 5));
        return internalServer;
      } catch (_) { } finally { internalClient.close(); }
    }
    final publicClient = MetapiClient(server: publicServer, token: token);
    try {
      await publicClient.validate().timeout(const Duration(seconds: 15));
      return publicServer;
    } finally { publicClient.close(); }
  }
  Future<void> connect() async {
    setState(() { busy = true; error = null; });
    MetapiClient? client;
    try {
      final server = ServerAddress.parse(address.text);
      final internal = internalAddress.text.trim().isEmpty ? null : ServerAddress.parse(internalAddress.text);
      final token = password.text.trim();
      if (token.isEmpty) throw const FormatException('请输入管理员 Token');
      final selectedServer = await selectReachableServer(server, internal, token);
      client = MetapiClient(server: selectedServer, token: token);
      await client.validate().timeout(const Duration(seconds: 30));
      await storage.write(key: 'metapim.session', value: jsonEncode({'server': server.toString(), 'token': token}));
      await storage.write(key: 'metapim.internalServer', value: internalAddress.text.trim());
      if (!mounted) return;
      password.clear();
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ServerScreen(
        server: server, token: token, internalAddress: internalAddress.text.trim().isEmpty
            ? null : ServerAddress.parse(internalAddress.text),
      )));
    } catch (e) {
      if (mounted) setState(() => error = e is TimeoutException ? '连接超时，请检查服务器地址和网络' : e.toString());
    } finally { client?.close(); if (mounted) setState(() => busy = false); }
  }
  @override
  void dispose() { address.dispose(); password.dispose(); internalAddress.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('连接 MetapiM')),
    body: SafeArea(child: restoring ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.all(24), children: [
      const Text('连接你的 Metapi 服务器', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
      const SizedBox(height: 12), const Text('网页功能与界面直接来自服务器；连接凭据保存在 iOS Keychain。'),
      const SizedBox(height: 24),
      TextField(controller: address, keyboardType: TextInputType.url, autocorrect: false, textCapitalization: TextCapitalization.none, decoration: const InputDecoration(labelText: '服务器地址', hintText: 'https://metapi.example.com', border: OutlineInputBorder())),
      const SizedBox(height: 16),
      TextField(controller: internalAddress, keyboardType: TextInputType.url, autocorrect: false, textCapitalization: TextCapitalization.none, decoration: const InputDecoration(labelText: '内网地址（可选）', hintText: 'http://192.168.1.10:3000', border: OutlineInputBorder())),
      const SizedBox(height: 16),
      TextField(controller: password, obscureText: true, autocorrect: false, enableSuggestions: false, decoration: const InputDecoration(labelText: '管理员密码 / Token', border: OutlineInputBorder()), onSubmitted: (_) { if (!busy) unawaited(connect()); }),
      const SizedBox(height: 12), if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      const SizedBox(height: 12), FilledButton(onPressed: busy ? null : connect, child: Text(busy ? '连接中…' : '连接')),
    ])),
  );
}

class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key, required this.server, required this.token, this.internalAddress});
  final ServerAddress server;
  final String token;
  final ServerAddress? internalAddress;
  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> with WidgetsBindingObserver {
  late final WebViewController controller;
  bool loading = true;
  bool refreshing = false;
  bool loggingOut = false;
  String? error;

  bool sessionInjected = false;
  late ServerAddress activeServer;
  ServerAddress? internalServer;
  bool selectingServer = false;

  Future<void> selectEnvironment({bool forceReload = false}) async {
    if (selectingServer || loggingOut) return;
    selectingServer = true;
    try {
      ServerAddress selected = widget.server;
      final internal = internalServer;
      if (internal != null) {
        final probe = MetapiClient(server: internal, token: widget.token);
        try {
          await probe.validate().timeout(const Duration(seconds: 4));
          selected = internal;
        } catch (_) {
          // A failed authenticated LAN probe falls back only to the configured public URL.
        } finally { probe.close(); }
      }
      if (!mounted || loggingOut) return;
      final changed = selected.toString() != activeServer.toString();
      if (changed) {
        activeServer = selected;
        sessionInjected = false;
      }
      if (changed || forceReload) {
        final current = changed ? null : Uri.tryParse(await controller.currentUrl() ?? '');
        if (!mounted || loggingOut) return;
        if (current != null && activeServer.contains(current)) {
          sessionInjected = false;
          await controller.reload();
        } else {
          await open();
        }
      }
    } on PlatformException {
      if (mounted && !loggingOut) setState(() { error = '无法刷新网页，请检查网络后重试'; loading = false; });
    } finally { selectingServer = false; }
    if (mounted && !loggingOut) unawaited(refreshWidget());
  }

  Future<void> editInternalAddress() async {
    final field = TextEditingController(text: internalServer?.toString() ?? '');
    final raw = await showDialog<String>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('内网地址'),
      content: TextField(controller: field, keyboardType: TextInputType.url,
        autocorrect: false, decoration: const InputDecoration(
          hintText: 'http://192.168.1.10:3000', helperText: '与外网指向同一服务；留空禁用')),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('取消')),
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(field.text.trim()), child: const Text('保存')),
      ],
    ));
    // The dialog field may remain mounted during the route's exit animation.
    if (raw == null || !mounted) return;
    try {
      final parsed = raw.isEmpty ? null : ServerAddress.parse(raw);
      await _ConnectionScreenState.storage.write(key: 'metapim.internalServer', value: raw);
      internalServer = parsed;
      await selectEnvironment();
    } catch (_) {
      if (mounted) setState(() => error = '内网地址无效，请输入完整 HTTP(S) 地址');
    }
  }
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    activeServer = widget.internalAddress ?? widget.server;
    internalServer = widget.internalAddress;
    controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..enableZoom(false)
      ..addJavaScriptChannel('MetapiMPullRefresh', onMessageReceived: (message) async {
        if (message.message != 'refresh' || !mounted || loading || loggingOut || selectingServer) return;
        final current = Uri.tryParse(await controller.currentUrl() ?? '');
        if (mounted && current != null && activeServer.contains(current)) {
          await selectEnvironment(forceReload: true);
        }
      })
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final target = Uri.tryParse(request.url);
          return target != null && activeServer.contains(target) ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onPageStarted: (_) { if (mounted) setState(() { loading = true; error = null; }); },
        onPageFinished: (url) async {
          final target = Uri.tryParse(url);
          if (target != null && activeServer.contains(target)) {
            _preventZoom = false;
            await _lockPageScale();
            try {
              await controller.runJavaScript(await rootBundle.loadString('assets/webview/pull_to_refresh.js'));
            } on PlatformException {
              // This document may have been replaced while the script loaded.
            }
            if (!sessionInjected) {
              sessionInjected = true;
              final token = jsonEncode(widget.token);
              final expiry = DateTime.now().add(const Duration(hours: 12)).millisecondsSinceEpoch;
              await controller.runJavaScript('''
                (() => {
                  const token = $token;
                  if (localStorage.getItem('auth_token') !== token ||
                      Number(localStorage.getItem('auth_token_expires_at') || 0) <= Date.now()) {
                    localStorage.setItem('auth_token', token);
                    localStorage.setItem('auth_token_expires_at', '$expiry');
                    location.reload();
                  }
                })();
              ''');
            }
          }
          if (mounted) setState(() => loading = false);
        },
        onWebResourceError: (e) { if (mounted && e.isForMainFrame == true) setState(() { error = '网页加载失败，请检查网络后重试'; loading = false; }); },
      ));
    unawaited(selectEnvironment(forceReload: true));
  }
  Future<void> open() async {
    // Load only the configured origin. Once its page finishes, the guarded
    // bootstrap above installs the existing web session and reloads once.
    try {
      await controller.loadRequest(activeServer.uri, headers: {'Cache-Control': 'no-cache'});
    } catch (_) { if (mounted) setState(() { error = '无法打开网页'; loading = false; }); }
  }
  Future<void> configureSharedGroup() async {
    final group = await const MethodChannel('metapim/shared-group').invokeMethod<String>('resolve');
    if (group == null || group.isEmpty) throw StateError('签名缺少共享容器');
    await HomeWidget.setAppGroupId(group);
  }
  Future<void> refreshWidget() async {
    if (!mounted || refreshing || loggingOut) return;
    final server = activeServer.toString();
    refreshing = true;

    try {
      await configureSharedGroup();
      await const MethodChannel('metapim/shared-group').invokeMethod<void>('saveSession', {
        'server': server, 'token': widget.token,
      });
      await const MethodChannel('metapim/shared-group').invokeMethod<void>('refreshSnapshot');
    } catch (e) {
      // Preserve the last successful snapshot and expose a safe error category.
      final reason = e is PlatformException ? (e.message ?? '共享缓存不可用')
          : '网络或 App Group 共享缓存不可用（SideStore 重签后请检查共享权限）';
      if (mounted && !loggingOut) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('小组件刷新失败：$reason')),
        );
      }
    } finally {
      refreshing = false;
      if (mounted && !loggingOut && activeServer.toString() != server) {
        unawaited(refreshWidget());
      }
    }
  }

  bool _preventZoom = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || loading || loggingOut) return;
    // Restore viewport scale without navigating or fetching any data.
    _preventZoom = false;
    unawaited(_lockPageScale());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _lockPageScale() async {
    if (_preventZoom) return;
    _preventZoom = true;
    try {
      await controller.runJavaScript('''
        (() => {
          const viewport = document.querySelector('meta[name="viewport"]');
          if (viewport) {
            const content = viewport.getAttribute('content') || '';
            const parts = content.split(',').map(v => v.trim()).filter(Boolean)
              .filter(v => !/^maximum-scale=/i.test(v) && !/^user-scalable=/i.test(v));
            parts.push('maximum-scale=1', 'user-scalable=no');
            viewport.setAttribute('content', parts.join(', '));
          }
          document.documentElement.style.setProperty('zoom', '1');
          document.body.style.setProperty('zoom', '1');
        })();
      ''');
    } catch (_) {
      _preventZoom = false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: Scaffold(
    floatingActionButton: Material(
      elevation: 3,
      shape: const CircleBorder(),
      color: Theme.of(context).colorScheme.surface,
      child: PopupMenuButton<String>(
        tooltip: '操作',
        icon: const Icon(Icons.settings_outlined, size: 22),
        onSelected: (action) async {
          if (action == 'internal') {
            await editInternalAddress();
            return;
          }

          if (action != 'logout') return;
          loggingOut = true;
          while (refreshing) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          try {
          await const MethodChannel('metapim/shared-group').invokeMethod<void>('clearSession');
          await _ConnectionScreenState.storage.delete(key: 'metapim.session');
          await controller.clearLocalStorage();
          await controller.clearCache();
          await configureSharedGroup();
          await HomeWidget.saveWidgetData<String>('metapim.snapshot', null);
          await HomeWidget.updateWidget(iOSName: 'MetapiMWidget');
          if (context.mounted) Navigator.of(context).pop();
          } catch (_) {
            loggingOut = false;
            if (mounted) setState(() => error = '登出未完成：无法清除共享凭据，请检查共享权限后重试');
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'internal', child: Text('内网地址')),
          PopupMenuItem(value: 'logout', child: Text('登出')),
        ],
      ),
    ),
    body: SafeArea(child: Column(children: [
      if (loading) const LinearProgressIndicator(),
      if (error != null) MaterialBanner(content: Text(error!), actions: [TextButton(onPressed: () => selectEnvironment(forceReload: true), child: const Text('重试'))]),
      Expanded(child: WebViewWidget(controller: controller)),
    ])),
    ),
  );
}
