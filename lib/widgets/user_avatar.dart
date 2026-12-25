import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/models.dart';

/// صورة المستخدم: بتعرض الصورة اللي اتظبطت في «حسابي» (data URI جوه
/// `user.raw['avatar']`)، ولو مفيش صورة بترجع للحروف الأولى.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.user,
    this.size = 48,
    this.backgroundColor = Colors.white24,
    this.textColor = Colors.white,
  });

  final SessionUser user;
  final double size;
  final Color backgroundColor;
  final Color textColor;

  Uint8List? get _bytes {
    final raw = user.raw['avatar'];
    final value = raw is String ? raw : '';
    if (!value.startsWith('data:image/')) return null;
    final comma = value.indexOf(',');
    if (comma < 0) return null;
    try {
      return base64Decode(value.substring(comma + 1));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: backgroundColor,
      backgroundImage: bytes == null ? null : MemoryImage(bytes),
      child: bytes != null
          ? null
          : Text(
              user.initials,
              style: TextStyle(
                color: textColor,
                fontWeight: FontWeight.w700,
                fontSize: size * 0.36,
              ),
            ),
    );
  }
}
