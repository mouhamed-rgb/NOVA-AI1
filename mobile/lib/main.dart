import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';

import 'config.dart';

void main() => runApp(const NovaApp());

class NovaApp extends StatelessWidget {
  const NovaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NOVA AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF080B14),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF63E6FF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const ChatScreen(),
    );
  }
}

class ChatMessage {
  ChatMessage(this.text, this.isUser);
  String text;
  final bool isUser;
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final _recorder = AudioRecorder();
  final List<ChatMessage> _messages = [];
  bool _busy = false;
  bool _recording = false;

  Future<void> _send() async {
    final prompt = _controller.text.trim();
    if (prompt.isEmpty || _busy || _recording) return;
    setState(() {
      _messages.add(ChatMessage(prompt, true));
      _messages.add(ChatMessage('', false));
      _busy = true;
      _controller.clear();
    });
    _jumpToBottom();

    try {
      final request = http.Request(
        'POST',
        Uri.parse('\${NovaConfig.apiBaseUrl}/api/chat/stream'),
      )..headers['Content-Type'] = 'application/json'
       ..body = jsonEncode({
         'messages': _messages
             .where((m) => m.text.isNotEmpty)
             .map((m) => {
               'role': m.isUser ? 'user' : 'assistant',
               'content': m.text,
             })
             .toList(),
       });

      final response = await request.send();
      if (response.statusCode != 200) {
        throw Exception('Server returned \${response.statusCode}');
      }
      var buffer = '';
      await for (final chunk in response.stream.transform(utf8.decoder)) {
        buffer += chunk;
        final events = buffer.split('\n\n');
        buffer = events.removeLast();
        for (final event in events) {
          if (!event.startsWith('data: ')) continue;
          final payload = event.substring(6);
          if (payload == '[DONE]') continue;
          final data = jsonDecode(payload) as Map<String, dynamic>;
          if (data['token'] != null && mounted) {
            setState(() => _messages.last.text += data['token'] as String);
            _jumpToBottom();
          }
          if (data['error'] != null) throw Exception(data['error']);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _messages.last.text = 'تعذر الاتصال بالخادم: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleRecording() async {
    if (_busy) return;
    if (_recording) {
      await _stopAndTranscribe();
      return;
    }

    try {
      final permitted = await _recorder.hasPermission();
      if (!permitted) {
        _showMessage('يرجى السماح باستخدام الميكروفون من إعدادات الهاتف.');
        return;
      }
      final path = '\${Directory.systemTemp.path}/nova_voice_\${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 128000,
          sampleRate: 44100,
        ),
        path: path,
      );
      if (mounted) setState(() => _recording = true);
      _showMessage('جارٍ التسجيل... اضغط الميكروفون مرة أخرى للإيقاف.');
    } catch (e) {
      _showMessage('تعذر بدء التسجيل: $e');
    }
  }

  Future<void> _stopAndTranscribe() async {
    String? path;
    try {
      path = await _recorder.stop();
    } catch (e) {
      _showMessage('تعذر إيقاف التسجيل: $e');
      return;
    }
    if (mounted) setState(() => _recording = false);
    if (path == null || !await File(path).exists()) {
      _showMessage('لم يتم العثور على التسجيل. حاول مرة أخرى.');
      return;
    }

    setState(() => _busy = true);
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('\${NovaConfig.apiBaseUrl}/api/audio/transcribe'),
      )..files.add(await http.MultipartFile.fromPath(
          'audio',
          path,
          filename: 'recording.m4a',
        ));
      final response = await request.send();
      final body = await response.stream.bytesToString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      if (response.statusCode >= 400) {
        throw Exception(data['error'] ?? 'Transcription failed');
      }
      final transcript = (data['text'] ?? '').toString().trim();
      if (transcript.isEmpty) {
        _showMessage('لم أسمع كلاماً واضحاً. حاول التسجيل مجدداً.');
      } else if (mounted) {
        setState(() => _controller.text = transcript);
        _showMessage('تم تحويل صوتك إلى نص. راجعه ثم اضغط إرسال.');
      }
    } catch (e) {
      _showMessage('فشل تحويل الصوت إلى نص: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _sendImage() async {
    if (_busy || _recording) return;
    final image = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (image == null) return;
    setState(() {
      _messages.add(ChatMessage('حلّل هذه الصورة من فضلك.', true));
      _messages.add(ChatMessage('جاري تحليل الصورة...', false));
      _busy = true;
    });
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('\${NovaConfig.apiBaseUrl}/api/vision'),
      )
        ..fields['prompt'] = 'Describe the image and answer in the user language.'
        ..files.add(await http.MultipartFile.fromPath('image', image.path));
      final streamed = await request.send();
      final body = await streamed.stream.bytesToString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      if (streamed.statusCode >= 400) throw Exception(data['error'] ?? 'Image request failed');
      if (mounted) setState(() => _messages.last.text = data['answer'] ?? '');
    } catch (e) {
      if (mounted) setState(() => _messages.last.text = 'فشل تحليل الصورة: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
      _jumpToBottom();
    }
  }

  void _jumpToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    _recorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.auto_awesome, color: Color(0xFF63E6FF)),
            SizedBox(width: 10),
            Text('NOVA AI', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.4)),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF152536),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF276078)),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Text('100 CREDITS', style: TextStyle(fontSize: 10, color: Color(0xFF8DEBFF))),
                ),
              ),
            ),
          )
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _messages.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_awesome, size: 58, color: Color(0xFF63E6FF)),
                        SizedBox(height: 18),
                        Text('مرحباً بك في NOVA AI', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                        SizedBox(height: 8),
                        Text('اسأل، أرسل صورة، وتحدث مع الذكاء الاصطناعي.', style: TextStyle(color: Colors.white60), textAlign: TextAlign.center),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final message = _messages[index];
                      return Align(
                        alignment: message.isUser ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 320),
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: message.isUser ? const Color(0xFF12384A) : const Color(0xFF151C2B),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: message.isUser ? const Color(0xFF276078) : const Color(0xFF29364B)),
                          ),
                          child: Text(message.text.isEmpty ? '...' : message.text),
                        ),
                      );
                    },
                  ),
          ),
          if (_recording)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text('● جارٍ تسجيل الصوت...', style: TextStyle(color: Color(0xFFFF6B6B))),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _busy || _recording ? null : _sendImage,
                    icon: const Icon(Icons.image_outlined, color: Color(0xFF63E6FF)),
                    tooltip: 'إرسال صورة',
                  ),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      minLines: 1,
                      maxLines: 5,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'اكتب رسالتك إلى NOVA...',
                        filled: true,
                        fillColor: const Color(0xFF151C2B),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: _busy ? null : _toggleRecording,
                    tooltip: _recording ? 'إيقاف التسجيل' : 'تسجيل صوت',
                    icon: Icon(
                      _recording ? Icons.stop_circle_outlined : Icons.mic_none_rounded,
                      color: _recording ? const Color(0xFFFF6B6B) : const Color(0xFF63E6FF),
                    ),
                  ),
                  IconButton.filled(
                    onPressed: _busy || _recording ? null : _send,
                    icon: const Icon(Icons.arrow_upward),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
