import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/svg.dart';

import '../../domain/general_manager.dart';
import '../../domain/game_data.dart';
import '../components/header_widget.dart';

class HomeView extends StatelessWidget {
  const HomeView({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
            child: Column(children: [
          const HomeHeader(),
          Expanded(
              child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('Fidgy',
                            style: Theme.of(context).textTheme.headlineMedium),
                        const SizedBox(height: 8),
                        const Text('Guided finger-region practice',
                            textAlign: TextAlign.center),
                        const SizedBox(height: 20),
                        Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SvgPicture.asset('assets/hand_left.svg',
                                  height: math.min(
                                      180.0, constraints.maxHeight * .38)),
                              const SizedBox(width: 32),
                              SvgPicture.asset('assets/hand_right.svg',
                                  height: math.min(
                                      180.0, constraints.maxHeight * .38)),
                            ]),
                        const SizedBox(height: 20),
                        Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 16,
                            runSpacing: 12,
                            children: [
                              ElevatedButton.icon(
                                  onPressed: GeneralManager.i.play,
                                  icon: const Icon(Icons.play_arrow),
                                  label: const Text('Begin practice')),
                              OutlinedButton.icon(
                                  key: const Key('open-session-history'),
                                  onPressed:
                                      GeneralManager.i.openSessionHistory,
                                  icon: const Icon(Icons.history),
                                  label: const Text('Session history')),
                            ]),
                        const SizedBox(height: 16),
                        if (GameData.i.loadError != null)
                          Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(GameData.i.loadError!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.red))),
                        const Text(
                            'Practice sessions are stored locally on this device. '
                            'The app does not provide a diagnosis or verify finger identity.',
                            textAlign: TextAlign.center),
                      ])),
            )),
          )),
        ])),
      );
}
