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
  // Keep the stored ID so existing users keep the same template slot.
  blueHour('sunset', 'Blue Hour', 'Icy periwinkle and midnight blue',
    PairzeeAppearance(
      light: AppearancePalette(background: Color(0xfff2f5ff), surface: Color(0xffe6ecfc), accent: Color(0xff4b56a1), text: Color(0xff222a49), sentBubble: Color(0xff495498), receivedBubble: Color(0xffdce5fd)),
      dark: AppearancePalette(background: Color(0xff101424), surface: Color(0xff1e2740), accent: Color(0xffacbaff), text: Color(0xffedf0ff), sentBubble: Color(0xffacbaff), receivedBubble: Color(0xff303b63)),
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
