import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const apiBaseUrl = String.fromEnvironment('API_BASE_URL',
    defaultValue: 'http://localhost:8000');
const appVersionLabel = 'v0.3.0 (Build 5)';

class AppPalette {
  static const navy = Color(0xff14263d);
  static const cream = Color(0xfff6f2ea);
  static const paper = Color(0xfffffdf8);
  static const gold = Color(0xfff6c667);
  static const mint = Color(0xff59a58c);
  static const mintPale = Color(0xffe5f3ee);
  static const coral = Color(0xffd56552);
  static const coralPale = Color(0xfffde8e2);
  static const bluePale = Color(0xffe5eeff);
  static const purplePale = Color(0xffeee8f7);
  static const muted = Color(0xff657184);
  static const line = Color(0xffe7dfd2);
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
    return SizedBox(
      width: size,
      height: size,
      child: Container(
        decoration: BoxDecoration(
          color: AppPalette.navy,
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
    return const Padding(
      padding: EdgeInsets.only(top: 24, bottom: 4),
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
