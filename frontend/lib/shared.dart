import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const apiBaseUrl = String.fromEnvironment('API_BASE_URL',
    defaultValue: 'http://localhost:8000');
const appVersionLabel = 'v0.7.0 (Build 10)';

class AppPalette {
  static bool dark = false;
  static const solid = Color(0xff14223c);
  static Color get ink =>
      dark ? const Color(0xffedf2fc) : const Color(0xff172941);
  static Color get cream =>
      dark ? const Color(0xff0b1323) : const Color(0xfff3f6fc);
  static Color get paper => dark ? const Color(0xff121e32) : Colors.white;
  static const gold = Color(0xffffc46b);
  static Color get mint =>
      dark ? const Color(0xff70dfb1) : const Color(0xff228762);
  static Color get mintPale =>
      dark ? const Color(0xff16372f) : const Color(0xffe5f6ee);
  static Color get coral =>
      dark ? const Color(0xffffa399) : const Color(0xffc55649);
  static Color get coralPale =>
      dark ? const Color(0xff3c242c) : const Color(0xffffeee9);
  static Color get bluePale =>
      dark ? const Color(0xff1c2a4a) : const Color(0xffeaf0ff);
  static Color get purplePale =>
      dark ? const Color(0xff2c2345) : const Color(0xfff0ebff);
  static Color get muted =>
      dark ? const Color(0xffa5b3cb) : const Color(0xff65758c);
  static Color get line =>
      dark ? const Color(0xff27354c) : const Color(0xffe4eaf2);
  static const accent = Color(0xff476bfa);
}

class ApiClient {
  ApiClient(this.token);
  String? token;

  Map<String, String> get headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Uri uri(String path) => Uri.parse('$apiBaseUrl$path');

  Future<dynamic> request(String method, String path,
      {Map<String, dynamic>? body}) async {
    final request = http.Request(method, uri(path));
    request.headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);
    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode >= 400) {
      String detail = 'Request failed';
      try {
        final decoded = jsonDecode(response.body);
        final payload =
            decoded is Map<String, dynamic> ? decoded['detail'] : decoded;
        if (payload is List &&
            payload.isNotEmpty &&
            payload.first is Map<String, dynamic>) {
          detail = payload.first['msg']?.toString() ?? payload.toString();
        } else {
          detail = payload.toString();
        }
      } catch (_) {}
      throw Exception(detail);
    }
    if (response.body.isEmpty) return null;
    return jsonDecode(response.body);
  }
}

class LogoBadge extends StatelessWidget {
  const LogoBadge({super.key, this.size = 44});
  final double size;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return SizedBox(
      width: size,
      height: size,
      child: Container(
        decoration: BoxDecoration(
          color: AppPalette.solid,
          borderRadius: BorderRadius.circular(size * .30),
          boxShadow: const [
            BoxShadow(
                color: Color(0x2614263d), blurRadius: 14, offset: Offset(0, 5))
          ],
        ),
        child: const Center(
          child: Icon(Icons.route_rounded, color: AppPalette.gold, size: 24),
        ),
      ),
    );
  }
}

class VersionFooter extends StatelessWidget {
  const VersionFooter({super.key});

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 4),
      child: Text(
        'GigOS $appVersionLabel',
        textAlign: TextAlign.center,
        style: TextStyle(
            color: AppPalette.muted,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: .4),
      ),
    );
  }
}
