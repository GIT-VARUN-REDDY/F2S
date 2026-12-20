import 'package:flutter/material.dart';

import 'appearance_colors.dart';

enum PairzeeTemplate {
  rose('rose', 'Roseglass', 'Cool pearl and near-black glass', PairzeeAppearance()),
  dusk('dusk', 'Lavender Hour', 'Lilac paper and twilight violet',
    PairzeeAppearance(
      light: AppearancePalette(background: Color(0xfff7f3ff), surface: Color(0xffeee6fa), accent: Color(0xff7854a4), text: Color(0xff292039), sentBubble: Color(0xff68468e), receivedBubble: Color(0xffe9def6)),
      dark: AppearancePalette(background: Color(0xff151020), surface: Color(0xff251c36), accent: Color(0xffc6a6f4), text: Color(0xfff7edff), sentBubble: Color(0xffc6a6f4), receivedBubble: Color(0xff382852)),
    )),
  tide('tide', 'Sea Glass', 'Cool mint and deep teal',
    PairzeeAppearance(
      light: AppearancePalette(background: Color(0xffeffaf7), surface: Color(0xffe4f4ef), accent: Color(0xff277567), text: Color(0xff183330), sentBubble: Color(0xff1d6559), receivedBubble: Color(0xffdaf0e9)),
      dark: AppearancePalette(background: Color(0xff071b19), surface: Color(0xff102c28), accent: Color(0xff8bd9c1), text: Color(0xffe2faf4), sentBubble: Color(0xff8bd9c1), receivedBubble: Color(0xff23453f)),
    )),
  sunset('sunset', 'Peach Nocturne', 'Warm peach and espresso',
    PairzeeAppearance(
      light: AppearancePalette(background: Color(0xfffff5ee), surface: Color(0xfffaeadf), accent: Color(0xffa45138), text: Color(0xff42271d), sentBubble: Color(0xff98432d), receivedBubble: Color(0xfffbe2d0)),
      dark: AppearancePalette(background: Color(0xff1b110e), surface: Color(0xff302019), accent: Color(0xfff1ad8b), text: Color(0xfffff1e4), sentBubble: Color(0xfff1ad8b), receivedBubble: Color(0xff4c3025)),
    ));

  const PairzeeTemplate(this.id, this.title, this.description, this.appearance);
  final String id, title, description;
  final PairzeeAppearance appearance;
  static const preferenceKey = 'pairzee.theme_template_v1';

  static PairzeeTemplate fromId(String? id) =>
      values.firstWhere((template) => template.id == id, orElse: () => rose);

  static PairzeeTemplate forAppearance(PairzeeAppearance appearance) =>
      values.firstWhere((template) => template.appearance == appearance, orElse: () => rose);
}
