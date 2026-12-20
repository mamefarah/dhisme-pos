import 'package:flutter/material.dart';
import '../i18n/app_language.dart';
import '../theme/app_theme.dart';

/// Product picture with a clear placeholder: when there is no photo, or it
/// cannot be loaded, the tile shows the product's initials and "No photo".
class ProductPhoto extends StatelessWidget {
  const ProductPhoto({
    super.key,
    required this.name,
    this.imageUrl,
    this.aspectRatio = 1.5,
    this.dimmed = false,
  });

  final String name;
  final String? imageUrl;
  final double aspectRatio;
  final bool dimmed;

  static String initialsOf(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    final letters = words.take(2).map((w) => String.fromCharCode(w.runes.first).toUpperCase());
    return letters.join();
  }

  bool get _hasUsableUrl {
    final uri = Uri.tryParse(imageUrl?.trim() ?? '');
    return uri != null && uri.hasAuthority && (uri.scheme == 'https' || uri.scheme == 'http');
  }

  @override
  Widget build(BuildContext context) {
    final photo = _hasUsableUrl
        ? Image.network(
            imageUrl!.trim(),
            fit: BoxFit.cover,
            cacheWidth: 480,
            gaplessPlayback: true,
            loadingBuilder: (context, child, progress) =>
                progress == null ? child : _Placeholder(name: name, loading: true),
            errorBuilder: (context, error, stack) => _Placeholder(name: name),
          )
        : _Placeholder(name: name);
    return Semantics(
      image: true,
      label: _hasUsableUrl ? name : '$name, ${context.tr('sawir ma jiro', 'no photo')}',
      child: ExcludeSemantics(
        child: AspectRatio(
          aspectRatio: aspectRatio,
          child: Opacity(opacity: dimmed ? 0.45 : 1, child: photo),
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.name, this.loading = false});
  final String name;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF3F4F66);
    return ColoredBox(
      color: const Color(0xFFE9EEF5),
      child: Center(
        child: loading
            ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: AppTheme.navy))
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.inventory_2_outlined, size: 26, color: ink),
                    const SizedBox(height: 2),
                    Text(ProductPhoto.initialsOf(name),
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.navy)),
                    Text(context.tr('Sawir ma jiro', 'No photo'),
                        style: const TextStyle(fontSize: 11, color: ink, fontWeight: FontWeight.w500)),
                  ]),
                ),
              ),
      ),
    );
  }
}
