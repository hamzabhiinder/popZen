import 'package:flutter/material.dart';

import '../games/cut_screen.dart';
import '../games/popit_screen.dart';
import '../games/sand_screen.dart';
import '../games/slime_screen.dart';

class _GameEntry {
  const _GameEntry(this.title, this.icon, this.color, this.builder);
  final String title;
  final IconData icon;
  final Color color;
  final WidgetBuilder? builder; // null = coming soon
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final games = <_GameEntry>[
      _GameEntry('Pop-It', Icons.bubble_chart_rounded, const Color(0xFFFF4081),
          (_) => const PopItScreen()),
      _GameEntry('Slime', Icons.water_drop_rounded, const Color(0xFF69F0AE),
          (_) => const SlimeScreen()),
      _GameEntry('Kinetic Sand', Icons.grain_rounded, const Color(0xFFFFD740),
          (_) => const SandScreen()),
      _GameEntry('Cut It', Icons.content_cut_rounded, const Color(0xFFFF80AB),
          (_) => const CutScreen()),
    ];

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('PopZen',
                  style: Theme.of(context)
                      .textTheme
                      .displaySmall
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text('Tap. Pop. Relax.',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white60)),
              const SizedBox(height: 24),
              Expanded(
                child: GridView.count(
                  crossAxisCount: 2,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                  children: [
                    for (final g in games) _GameCard(entry: g),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GameCard extends StatelessWidget {
  const _GameCard({required this.entry});
  final _GameEntry entry;

  @override
  Widget build(BuildContext context) {
    final soon = entry.builder == null;
    return Opacity(
      opacity: soon ? 0.5 : 1,
      child: Material(
        color: entry.color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: soon
              ? () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Coming soon!')))
              : () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: entry.builder!)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(entry.icon, size: 56, color: entry.color),
              const SizedBox(height: 12),
              Text(entry.title,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              if (soon)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('Coming soon',
                      style: TextStyle(color: Colors.white54, fontSize: 12)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
