// Visual style: colours (Palette), text styles (Txt) and the app theme, in an iOS-like design.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

class Palette {
  static const tint = Color(0xFF007AFF);
  static const tintInk = Color(0xFF0062CC);
  static const green = Color(0xFF34C759);
  static const greenInk = Color(0xFF1E7B34);
  static const orange = Color(0xFFFF9500);
  static const orangeInk = Color(0xFFB25000);
  static const red = Color(0xFFFF3B30);
  static const redInk = Color(0xFFC4001A);
  static const indigo = Color(0xFF5856D6);
  static const indigoInk = Color(0xFF3634A3);
  static const teal = Color(0xFF30B0C7);
  static const gray = Color(0xFF8E8E93);
  static const grayInk = Color(0xFF636366);
  static const label = Color(0xFF000000);
  static const secondary = Color(0x993C3C43);
  static const tertiary = Color(0x4D3C3C43);
  static const separator = Color(0x4A3C3C43);
  static const background = Color(0xFFF2F2F7);
  static const card = Color(0xFFFFFFFF);
  static const pressed = Color(0xFFE5E5EA);
  static const fill = Color(0x1F787880);
  static const bubble = Color(0xFFE9E9EB);
  static const bar = Color(0xF0F9F9F9);
}

class Txt {
  static const String font = 'Inter';
  static const List<String> fallback = <String>['PlexArabic'];

  static const largeTitle = TextStyle(
    fontFamily: font,
    fontFamilyFallback: fallback,
    fontSize: 34,
    height: 1.18,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.74,
    color: Palette.label,
  );
  static const title1 = TextStyle(
    fontFamily: font,
    fontFamilyFallback: fallback,
    fontSize: 28,
    height: 1.2,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    color: Palette.label,
  );
  static const title2 = TextStyle(
    fontFamily: font,
    fontFamilyFallback: fallback,
    fontSize: 22,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.42,
    color: Palette.label,
  );
  static const title3 = TextStyle(
    fontFamily: font,
    fontFamilyFallback: fallback,
    fontSize: 20,
    height: 1.25,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.36,
    color: Palette.label,
  );
  static const headline = TextStyle(
    fontFamily: font,
    fontFamilyFallback: fallback,
    fontSize: 17,
    height: 1.3,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.22,
    color: Palette.label,
  );
  static const body = TextStyle(
    fontFamily: font,
    fontFamilyFallback: fallback,
    fontSize: 17,
    height: 1.3,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.22,
    color: Palette.label,
  );
  static const callout = TextStyle(
    fontFamily: font,
    fontFamilyFallback: fallback,
    fontSize: 16,
    height: 1.3,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.18,
    color: Palette.label,
  );
  static const subhead = TextStyle(
    fontFamily: font,
    fontFamilyFallback: fallback,
    fontSize: 15,
    height: 1.33,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.13,
    color: Palette.label,
  );
  static const subheadSecondary = TextStyle(
    fontFamily: font,
    fontFamilyFallback: fallback,
    fontSize: 15,
    height: 1.33,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.13,
    color: Palette.secondary,
  );
  static const footnote = TextStyle(
    fontFamily: font,
    fontFamilyFallback: fallback,
    fontSize: 13,
    height: 1.35,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.04,
    color: Palette.secondary,
  );
  static const caption = TextStyle(
    fontFamily: font,
    fontFamilyFallback: fallback,
    fontSize: 12,
    height: 1.33,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    color: Palette.secondary,
  );
  static const sectionHeader = TextStyle(
    fontFamily: font,
    fontFamilyFallback: fallback,
    fontSize: 13,
    height: 1.35,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.04,
    color: Palette.secondary,
  );
}

ThemeData appTheme() {
  return ThemeData(
    useMaterial3: true,
    fontFamily: Txt.font,
          fontFamilyFallback: Txt.fallback,
    platform: TargetPlatform.iOS,
    scaffoldBackgroundColor: Palette.background,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Palette.tint,
      primary: Palette.tint,
      surface: Palette.background,
    ),
    cupertinoOverrideTheme: const CupertinoThemeData(
      primaryColor: Palette.tint,
      scaffoldBackgroundColor: Palette.background,
      barBackgroundColor: Palette.bar,
      textTheme: CupertinoTextThemeData(
        primaryColor: Palette.tint,
        textStyle: Txt.body,
        actionTextStyle: TextStyle(
          fontFamily: Txt.font,
          fontFamilyFallback: Txt.fallback,
          fontSize: 17,
          letterSpacing: -0.22,
          color: Palette.tint,
        ),
        navTitleTextStyle: Txt.headline,
        navLargeTitleTextStyle: Txt.largeTitle,
        navActionTextStyle: TextStyle(
          fontFamily: Txt.font,
          fontFamilyFallback: Txt.fallback,
          fontSize: 17,
          letterSpacing: -0.22,
          color: Palette.tint,
        ),
        tabLabelTextStyle: TextStyle(
          fontFamily: Txt.font,
          fontFamilyFallback: Txt.fallback,
          fontSize: 10,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.1,
          color: Palette.gray,
        ),
        pickerTextStyle: TextStyle(
          fontFamily: Txt.font,
          fontFamilyFallback: Txt.fallback,
          fontSize: 21,
          letterSpacing: -0.6,
          color: Palette.label,
        ),
        dateTimePickerTextStyle: TextStyle(
          fontFamily: Txt.font,
          fontFamilyFallback: Txt.fallback,
          fontSize: 21,
          letterSpacing: -0.6,
          color: Palette.label,
        ),
      ),
    ),
  );
}
