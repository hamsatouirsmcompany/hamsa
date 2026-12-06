import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'api.dart';

const _gold = Color(0xFFF5C50F);

// شاشة البث من كاميرا الموبايل (للإدارة بس): نفس فكرة liveadmin.html (WHIP على Cloudflare)
class BroadcastPage extends StatefulWidget {
  const BroadcastPage({super.key});
  @override
  State<BroadcastPage> createState() => _BcS();
}

class _BcS extends State<BroadcastPage> {
  final renderer = RTCVideoRenderer();
  MediaStream? ms;
  RTCPeerConnection? pc;
  MediaRecorder? rec;
  Timer? tick;
  Map liveCfg = {};
  String whip = '', state = 'idle', info = '', recFile = '';
  bool front = false, record = true, busy = false, ready = false;
  int secs = 0;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    renderer.initialize().then((_) => openCam());
    loadCfg();
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    tick?.cancel();
    WakelockPlus.disable();
    pc?.close();
    ms?.getTracks().forEach((t) => t.stop());
    ms?.dispose();
    renderer.dispose();
    super.dispose();
  }

  Future<void> openCam() async {
    try {
      ms = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': {'facingMode': 'environment', 'width': {'ideal': 1280}, 'height': {'ideal': 720}, 'frameRate': {'ideal': 30}},
      });
      renderer.srcObject = ms;
      if (mounted) setState(() => ready = true);
    } catch (_) {
      if (mounted) setState(() => info = 'اسمح للتطبيق بالكاميرا والمايك');
    }
  }

  Future<void> loadCfg() async {
    try {
      final r = await Api.post('liveGet');
      liveCfg = Map.from((r['live'] ?? {}) as Map);
      whip = '${r['whip'] ?? ''}';
    } catch (e) {
      if (mounted) setState(() => info = msg(e));
    }
  }

  Future<void> setStatus(String s) async {
    try {
      await Api.post('liveSave', {'live': {...liveCfg, 'status': s}, 'whip': whip});
      liveCfg['status'] = s;
    } catch (_) {}
  }

  Future<void> startRecording() async {
    if (!record || !Platform.isAndroid) return;
    try {
      final base = await getExternalStorageDirectory();
      final dir = Directory('${base!.path}/Movies');
      await dir.create(recursive: true);
      recFile = '${dir.path}/hamsa_live_${DateTime.now().millisecondsSinceEpoch}.mp4';
      rec = MediaRecorder();
      await rec!.start(recFile, videoTrack: ms!.getVideoTracks().first, audioChannel: RecorderAudioChannel.INPUT);
    } catch (_) {
      rec = null;
      recFile = '';
      if (mounted) setState(() => info = 'البث شغال، لكن تسجيل الموبايل ما اشتغلش');
    }
  }

  Future<void> teardown() async {
    tick?.cancel();
    if (rec != null) {
      try { await rec!.stop(); } catch (_) {}
      rec = null;
    }
    try { await pc?.close(); } catch (_) {}
    pc = null;
    await WakelockPlus.disable();
  }

  Future<void> start() async {
    if (busy || ms == null) return;
    if (!RegExp(r'^https://[\w.-]+\.cloudflarestream\.com/').hasMatch(whip)) {
      setState(() => info = 'رابط WHIP مش متسجل، ضيفه من لوحة التحكم الأول');
      return;
    }
    setState(() { busy = true; info = ''; state = 'connecting'; recFile = ''; });
    try {
      pc = await createPeerConnection({'iceServers': [{'urls': 'stun:stun.cloudflare.com:3478'}], 'bundlePolicy': 'max-bundle'});
      for (final t in ms!.getTracks()) {
        await pc!.addTransceiver(track: t, init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendOnly, streams: [ms!]));
      }
      pc!.onConnectionState = (s) {
        if (!mounted) return;
        if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed || s == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
          setState(() => info = 'انقطع الاتصال بالإنترنت');
        }
      };
      final gathered = Completer<void>();
      pc!.onIceGatheringState = (s) {
        if (s == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
      };
      await pc!.setLocalDescription(await pc!.createOffer());
      await Future.any([gathered.future, Future.delayed(const Duration(milliseconds: 2500))]);
      final ld = await pc!.getLocalDescription();
      final r = await http.post(Uri.parse(whip), headers: {'Content-Type': 'application/sdp'}, body: ld!.sdp);
      if (r.statusCode < 200 || r.statusCode >= 300) throw Exception('Cloudflare رفض الاتصال (${r.statusCode})');
      await pc!.setRemoteDescription(RTCSessionDescription(r.body, 'answer'));
      await WakelockPlus.enable();
      secs = 0;
      tick = Timer.periodic(const Duration(seconds: 1), (_) { if (mounted) setState(() => secs++); });
      if (mounted) setState(() => state = 'live');
      await startRecording();
      await setStatus('live');
    } catch (e) {
      await teardown();
      if (mounted) setState(() { state = 'idle'; info = msg(e); });
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> stop() async {
    setState(() => busy = true);
    final f = recFile;
    await teardown();
    await setStatus('ended');
    if (mounted) setState(() { state = 'idle'; busy = false; info = f.isNotEmpty ? 'اتحفظ التسجيل في:\n$f' : 'انتهى البث'; });
  }

  Future<void> flip() async {
    final tr = ms?.getVideoTracks().firstOrNull;
    if (tr == null || state != 'idle') return;
    await Helper.switchCamera(tr);
    if (mounted) setState(() => front = !front);
  }

  String get clock => '${(secs ~/ 60).toString().padLeft(2, '0')}:${(secs % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final live = state == 'live';
    return WillPopScope(
      onWillPop: () async {
        if (state != 'idle') {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('وقف البث الأول')));
          return false;
        }
        return true;
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: [
          if (ready) RTCVideoView(renderer, mirror: front, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover) else const Center(child: CircularProgressIndicator(color: _gold)),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99000000), Color(0x00000000), Color(0x00000000), Color(0xAA000000)], stops: [0, .25, .65, 1]))),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Row(children: [
                  if (live) Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5), decoration: BoxDecoration(color: const Color(0xFFD93025), borderRadius: BorderRadius.circular(20)), child: Text('مباشر  $clock', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
                  if (live && rec != null) Container(margin: const EdgeInsetsDirectional.only(start: 8), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)), child: const Text('● بيتسجل على الموبايل', style: TextStyle(color: Colors.white, fontSize: 12))),
                  const Spacer(),
                  if (!live && !busy) IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white)),
                ]),
                const Spacer(),
                if (info.isNotEmpty) Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(14)), child: Text(info, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 13))),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (!live) IconButton.filled(style: IconButton.styleFrom(backgroundColor: Colors.white24), onPressed: busy ? null : flip, icon: const Icon(Icons.cameraswitch, color: Colors.white)),
                  const SizedBox(width: 24),
                  GestureDetector(
                    onTap: busy ? null : (live ? stop : start),
                    child: Container(
                      width: 74, height: 74,
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4), color: Colors.transparent),
                      padding: const EdgeInsets.all(6),
                      child: busy
                          ? const CircularProgressIndicator(color: _gold)
                          : Container(decoration: BoxDecoration(color: live ? const Color(0xFFD93025) : _gold, shape: live ? BoxShape.rectangle : BoxShape.circle, borderRadius: live ? BorderRadius.circular(10) : null)),
                    ),
                  ),
                  const SizedBox(width: 24),
                  if (!live && Platform.isAndroid)
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      Switch(value: record, activeColor: _gold, onChanged: busy ? null : (v) => setState(() => record = v)),
                      const Text('سجّل على الموبايل', style: TextStyle(color: Colors.white, fontSize: 11)),
                    ]),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
