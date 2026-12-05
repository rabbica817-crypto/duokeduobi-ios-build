import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../api/config.dart';
import '../theme/app_theme.dart';

class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.url,
    required this.name,
    this.size = 36,
  });

  final String url;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final fullUrl = ApiConfig.media(url);

    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: palette.primarySoft,
      child: Text(
        name.trim().isEmpty ? '?' : name.trim().characters.first,
        style: TextStyle(
          color: palette.primary,
          fontSize: size * 0.42,
          fontWeight: FontWeight.w600,
        ),
      ),
    );

    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: fullUrl.isEmpty
            ? fallback
            : CachedNetworkImage(
                imageUrl: fullUrl,
                width: size,
                height: size,
                fit: BoxFit.cover,
                placeholder: (context, url) => fallback,
                errorWidget: (context, url, error) => fallback,
                fadeInDuration: const Duration(milliseconds: 150),
              ),
      ),
    );
  }
}
