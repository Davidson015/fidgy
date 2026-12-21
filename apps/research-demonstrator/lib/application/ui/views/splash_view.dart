import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../common/presentation/presentation.dart';
import '../../domain/game_data.dart';
import '../../domain/general_manager.dart';
import 'home_view.dart';

class SplashView extends StatefulWidget {
  const SplashView({super.key});

  @override
  State<SplashView> createState() => _SplashViewState();
}

class _SplashViewState extends State<SplashView> {
  @override
  void initState() {
    _loadAndOpen();
    super.initState();
  }

  Future<void> _loadAndOpen() async {
    try {
      await GameData.i.initialise();
    } catch (_) {
      // The Home view shows the load error; corrupt legacy scores are preserved.
    }
    try {
      await GeneralManager.i.practiceLayoutSettings.load();
    } catch (_) {
      // An unavailable preference keeps the default, without changing records.
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    if (!mounted) return;
    AppNavigator.main.pushReplacement(const HomeView(), routeName: 'HomeView');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.of(context).mainGreen,
      body: Center(
        child: Text(
          'fidgy',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 128.t,
            color: AppColors.of(context).textStrong,
          ),
        ).animate().shake(
              curve: Curves.easeOutQuad,
              duration: 3.seconds,
              hz: 1,
            ),
      ),
    );
  }
}
