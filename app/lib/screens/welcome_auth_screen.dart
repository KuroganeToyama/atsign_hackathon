import 'dart:convert';
import 'dart:typed_data';

import 'package:at_auth/at_auth.dart';
import 'package:at_client_flutter/at_client_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config_screen.dart';
import 'role_select_screen.dart';

/// Web-compatible AtKeysIo that reads keys from in-memory bytes.
class _BytesAtKeysIo extends WrittenAtKeysIo {
  final Uint8List _bytes;
  _BytesAtKeysIo(this._bytes);

  @override
  Future<AtKeys> read(String atSign) async {
    Map<String, dynamic> data = jsonDecode(utf8.decode(_bytes));
    data = await decodeAtKeys(data);
    return decryptAtKeysWithSelfEncKey(data, PkamAuthMode.keysFile);
  }

  @override
  Future write(String atSign, AtKeys atKeys) async {}
}

class WelcomeAuthScreen extends StatefulWidget {
  const WelcomeAuthScreen({super.key});

  @override
  State<WelcomeAuthScreen> createState() => _WelcomeAuthScreenState();
}

class _WelcomeAuthScreenState extends State<WelcomeAuthScreen> {
  static const _namespace = 'intel';
  bool _loading = false;
  String? _error;

  String _extractAtsign(String filename) {
    final base = filename.replaceFirst(RegExp(r'\.[aA][tT][kK]eys$'), '');
    final atsign = base.replaceFirst(RegExp(r'_key$'), '');
    return atsign.startsWith('@') ? atsign : '@$atsign';
  }

  Future<void> _loginWithFile() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['atKeys'],
        withData: true,
      );

      if (result == null || result.files.isEmpty || !mounted) {
        setState(() => _loading = false);
        return;
      }

      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null) {
        setState(() {
          _loading = false;
          _error = 'Could not read file bytes. Please try again.';
        });
        return;
      }

      final atSign = _extractAtsign(file.name);
      final atKeysIo = _BytesAtKeysIo(bytes);

      final authRequest = AtAuthRequest(
        atSign,
        atKeysIo: atKeysIo,
        rootDomain: AtRootDomain.atsignDomain,
      );

      if (!mounted) return;
      final response = await PkamDialog.show(
        context,
        request: authRequest,
      );

      if (response == null || !response.isSuccessful || !mounted) {
        setState(() {
          _loading = false;
          _error = 'Authentication failed or was cancelled.';
        });
        return;
      }

      final storagePath = kIsWeb
          ? 'intel_pipeline'
          : (await getApplicationSupportDirectory()).path;
      final acp = AtClientPreference()
        ..rootDomain = authRequest.rootDomain.rootDomain
        ..rootPort = authRequest.rootDomain.rootPort
        ..namespace = _namespace
        ..commitLogPath = storagePath
        ..hiveStoragePath = storagePath;

      await AtClientManager.getInstance().setCurrentAtSign(
        response.atSign,
        _namespace,
        acp,
        enrollmentId: response.enrollmentId,
        atChops: response.atChops,
        atLookUp: response.atLookUp,
      );

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('stored_atsign', response.atSign);

      if (!mounted) return;

      final orchestratorAtsign = prefs.getString('orchestrator_atsign') ?? '';
      if (orchestratorAtsign.isEmpty) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) =>
                ConfigScreen(authenticatedAtsign: response.atSign),
          ),
        );
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => RoleSelectScreen(
              authenticatedAtsign: response.atSign,
              orchestratorAtsign: orchestratorAtsign,
              adminAtsign: prefs.getString('admin_atsign') ?? '',
              auditLoggerAtsign:
                  prefs.getString('audit_logger_atsign') ?? '',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(40),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lock_outline,
                    size: 56, color: Color(0xFF1A237E)),
                const SizedBox(height: 24),
                Text(
                  'Sign In',
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'Upload your .atKeys file to authenticate.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 32),
                if (_error != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _error!,
                      style: TextStyle(
                          color: Theme.of(context)
                              .colorScheme
                              .onErrorContainer),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: _loading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.upload_file),
                    label: Text(
                        _loading ? 'Authenticating…' : 'Upload .atKeys File'),
                    onPressed: _loading ? null : _loginWithFile,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Your .atKeys file was downloaded when you registered your '
                  'Atsign at my.atsign.com/starterpack_app.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

