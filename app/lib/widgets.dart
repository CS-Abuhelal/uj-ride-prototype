// Reusable UI parts used by the screens: loading and error states, sections, list items,
// buttons, status pills, trip cards, inputs and pickers.

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'lang.dart';
import 'style.dart';

// Base for screens that load data: shows a loader, an error with Retry, then the content.
abstract class LoadState<W extends StatefulWidget> extends State<W> {
  bool loading = true;
  String? error;

  Future<void> fetch();

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    try {
      await fetch();
      error = null;
    } catch (e) {
      error = errorText(e);
    }
    if (mounted) {
      setState(() => loading = false);
    }
  }

  Future<void> reload() async {
    setState(() {
      loading = true;
      error = null;
    });
    await refresh();
  }

  Widget page({
    required String title,
    Widget? trailing,
    Widget? bottom,
    required List<Widget> Function() children,
  }) {
    final ready = !loading && error == null;
    return PageScroll(
      title: title,
      trailing: trailing,
      onRefresh: refresh,
      bottom: ready ? bottom : null,
      placeholder: loading
          ? const LoadingBox()
          : (error != null ? ErrorBox(message: error!, onRetry: reload) : null),
      children: ready ? children() : const <Widget>[],
    );
  }
}

class PageScroll extends StatelessWidget {
  const PageScroll({
    super.key,
    required this.title,
    this.trailing,
    this.onRefresh,
    this.placeholder,
    this.bottom,
    this.children = const <Widget>[],
  });

  final String title;
  final Widget? trailing;
  final Future<void> Function()? onRefresh;
  final Widget? placeholder;
  final Widget? bottom;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scroll = CustomScrollView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        CupertinoSliverNavigationBar(
          largeTitle: Tx(title),
          trailing: trailing,
          backgroundColor: Palette.bar,
          border: const Border(bottom: BorderSide(color: Palette.separator, width: 0.0)),
          transitionBetweenRoutes: false,
        ),
        if (onRefresh != null) CupertinoSliverRefreshControl(onRefresh: onRefresh),
        if (placeholder != null)
          SliverFillRemaining(hasScrollBody: false, child: placeholder!)
        else
          SliverSafeArea(
            top: false,
            sliver: SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              sliver: SliverList(delegate: SliverChildListDelegate(children)),
            ),
          ),
      ],
    );
    if (bottom == null) return scroll;
    return Column(
      children: [
        Expanded(child: scroll),
        BottomBar(child: bottom!),
      ],
    );
  }
}

// The bottom tab bar of the main screen.
class BottomBar extends StatelessWidget {
  const BottomBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: const BoxDecoration(
            color: Palette.bar,
            border: Border(top: BorderSide(color: Palette.separator, width: 0.0)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class LoadingBox extends StatelessWidget {
  const LoadingBox({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(child: CupertinoActivityIndicator(radius: 13));
  }
}

class ErrorBox extends StatelessWidget {
  const ErrorBox({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(CupertinoIcons.wifi_exclamationmark, size: 52, color: Palette.gray),
            const SizedBox(height: 14),
            const Tx('Couldn\'t Load', style: Txt.title3),
            const SizedBox(height: 6),
            Tx(message, textAlign: TextAlign.center, style: Txt.subheadSecondary),
            const SizedBox(height: 10),
            CupertinoButton(onPressed: onRetry, child: const Tx('Try Again')),
          ],
        ),
      ),
    );
  }
}

class EmptyBox extends StatelessWidget {
  const EmptyBox({super.key, required this.icon, required this.title, this.text});

  final IconData icon;
  final String title;
  final String? text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 50, color: Palette.tertiary),
          const SizedBox(height: 12),
          Tx(title, textAlign: TextAlign.center, style: Txt.title3.copyWith(color: Palette.secondary)),
          if (text != null) ...[
            const SizedBox(height: 6),
            Tx(text!, textAlign: TextAlign.center, style: Txt.subheadSecondary),
          ],
        ],
      ),
    );
  }
}

class Tx extends StatelessWidget {
  const Tx(this.text, {super.key, this.style, this.textAlign, this.maxLines, this.overflow});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    return Text(tr(text), style: style, textAlign: textAlign, maxLines: maxLines, overflow: overflow);
  }
}

class Chevron extends StatelessWidget {
  const Chevron({super.key, this.color = Palette.tertiary});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Icon(
      rtl ? CupertinoIcons.chevron_back : CupertinoIcons.chevron_forward,
      size: 17,
      color: color,
    );
  }
}

class Hairline extends StatelessWidget {
  const Hairline({super.key, this.indent = 16});

  final double indent;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsetsDirectional.only(start: indent),
      height: 0.5,
      color: Palette.separator,
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
      child: Row(
        children: [
          Expanded(child: Tx(text, style: Txt.title3)),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class Section extends StatelessWidget {
  const Section({super.key, this.header, this.footer, required this.children, this.indent = 16});

  final String? header;
  final String? footer;
  final List<Widget> children;
  final double indent;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(Hairline(indent: indent));
      rows.add(children[i]);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 7),
              child: Text(tr(header!).toUpperCase(), style: Txt.sectionHeader),
            ),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ColoredBox(
              color: Palette.card,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 7, 16, 0),
              child: Tx(footer!, style: Txt.footnote),
            ),
        ],
      ),
    );
  }
}

class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.onTap, required this.child, this.radius = 0, this.color = Palette.card});

  final VoidCallback onTap;
  final Widget child;
  final double radius;
  final Color color;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool down = false;

  void press(bool value) {
    if (down != value && mounted) {
      setState(() => down = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => press(true),
      onTapUp: (_) => press(false),
      onTapCancel: () => press(false),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          color: down ? Palette.pressed : widget.color,
          borderRadius: BorderRadius.circular(widget.radius),
        ),
        child: widget.child,
      ),
    );
  }
}

class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, this.color = Palette.tint, this.size = 30});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size * 0.24)),
      child: Icon(icon, color: CupertinoColors.white, size: size * 0.6),
    );
  }
}

class Item extends StatelessWidget {
  const Item({
    super.key,
    required this.title,
    this.subtitle,
    this.value,
    this.icon,
    this.iconColor = Palette.tint,
    this.leading,
    this.trailing,
    this.onTap,
    this.chevron = false,
    this.titleColor,
    this.multiline = false,
    this.valueWidth = 190,
  });

  final String title;
  final String? subtitle;
  final String? value;
  final IconData? icon;
  final Color iconColor;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final double valueWidth;
  final bool chevron;
  final Color? titleColor;
  final bool multiline;

  @override
  Widget build(BuildContext context) {
    final lead = leading ?? (icon == null ? null : IconTile(icon: icon!, color: iconColor));
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            if (lead != null) ...[lead, const SizedBox(width: 14)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Tx(
                    title,
                    style: titleColor == null ? Txt.body : Txt.body.copyWith(color: titleColor),
                    maxLines: multiline ? null : 1,
                    overflow: multiline ? null : TextOverflow.ellipsis,
                  ),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Tx(
                        subtitle!,
                        style: Txt.subheadSecondary,
                        maxLines: multiline ? null : 2,
                        overflow: multiline ? null : TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
            if (value != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: valueWidth),
                  child: Tx(
                    value!,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.body.copyWith(color: Palette.secondary),
                  ),
                ),
              ),
            if (trailing != null) Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: trailing!),
            if (chevron)
              const Padding(
                padding: EdgeInsetsDirectional.only(start: 6),
                child: Chevron(),
              ),
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return Pressable(onTap: onTap!, child: row);
  }
}

class CardBox extends StatelessWidget {
  const CardBox({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.only(bottom: 14),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding, child: child);
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [
            BoxShadow(color: Color(0x0D000000), blurRadius: 16, offset: Offset(0, 4)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: onTap == null
              ? ColoredBox(color: Palette.card, child: content)
              : Pressable(onTap: onTap!, child: content),
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = Palette.tint, this.ink = Palette.tintInk, this.icon});

  final String text;
  final Color color;
  final Color ink;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: ink),
            const SizedBox(width: 4),
          ],
          Tx(text, style: Txt.caption.copyWith(color: ink, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

// Coloured label for a trip, booking or payment status.
class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key, this.payment = false});

  final dynamic status;
  final bool payment;

  @override
  Widget build(BuildContext context) {
    final s = (status ?? '').toString();
    String text;
    Color color;
    Color ink;
    if (payment) {
      switch (s) {
        case 'CONFIRMED':
          text = 'Paid';
          color = Palette.green;
          ink = Palette.greenInk;
          break;
        case 'PAID_DECLARED':
          text = 'Waiting for driver';
          color = Palette.orange;
          ink = Palette.orangeInk;
          break;
        default:
          text = 'Not paid';
          color = Palette.orange;
          ink = Palette.orangeInk;
      }
    } else {
      switch (s) {
        case 'PENDING':
          text = 'Waiting';
          color = Palette.orange;
          ink = Palette.orangeInk;
          break;
        case 'CONFIRMED':
          text = 'Confirmed';
          color = Palette.green;
          ink = Palette.greenInk;
          break;
        case 'COMPLETED':
          text = 'Completed';
          color = Palette.gray;
          ink = Palette.grayInk;
          break;
        case 'REJECTED':
          text = 'Declined';
          color = Palette.red;
          ink = Palette.redInk;
          break;
        case 'CANCELLED':
          text = 'Cancelled';
          color = Palette.red;
          ink = Palette.redInk;
          break;
        case 'EXPIRED':
          text = 'Expired';
          color = Palette.gray;
          ink = Palette.grayInk;
          break;
        case 'PUBLISHED':
          text = 'Open';
          color = Palette.tint;
          ink = Palette.tintInk;
          break;
        case 'IN_PROGRESS':
          text = 'On the way';
          color = Palette.indigo;
          ink = Palette.indigoInk;
          break;
        case 'APPROVED':
        case 'ACTIVE':
          text = s == 'ACTIVE' ? 'Active' : 'Approved';
          color = Palette.green;
          ink = Palette.greenInk;
          break;
        case 'SUSPENDED':
          text = 'Suspended';
          color = Palette.red;
          ink = Palette.redInk;
          break;
        case 'OPEN':
          text = 'New';
          color = Palette.orange;
          ink = Palette.orangeInk;
          break;
        case 'UNDER_REVIEW':
          text = 'In review';
          color = Palette.tint;
          ink = Palette.tintInk;
          break;
        default:
          text = pretty(s);
          color = Palette.gray;
          ink = Palette.grayInk;
      }
    }
    return Pill(text, color: color, ink: ink);
  }
}

// Main action button of a screen, with a busy state.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton(this.label, {super.key, required this.onPressed, this.busy = false, this.color = Palette.tint, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: CupertinoButton(
        color: color,
        disabledColor: color.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 16),
        onPressed: busy ? null : onPressed,
        child: busy
            ? const CupertinoActivityIndicator(color: CupertinoColors.white)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: CupertinoColors.white, size: 19),
                    const SizedBox(width: 7),
                  ],
                  Tx(label, style: Txt.headline.copyWith(color: CupertinoColors.white)),
                ],
              ),
      ),
    );
  }
}

class TintButton extends StatelessWidget {
  const TintButton(this.label, {super.key, required this.onPressed, this.color = Palette.tint, this.ink = Palette.tintInk, this.icon, this.filled = false});

  final String label;
  final VoidCallback? onPressed;
  final Color color;
  final Color ink;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? CupertinoColors.white : ink;
    return CupertinoButton(
      color: filled ? color : color.withValues(alpha: 0.13),
      borderRadius: BorderRadius.circular(20),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      minimumSize: const Size(36, 34),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 5),
          ],
          Tx(label, style: Txt.subhead.copyWith(color: fg, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 40});

  final dynamic name;
  final double size;

  static const _pairs = [
    [Color(0xFF64D2FF), Color(0xFF0A84FF)],
    [Color(0xFF5E5CE6), Color(0xFFBF5AF2)],
    [Color(0xFF30D158), Color(0xFF00A86B)],
    [Color(0xFFFF9F0A), Color(0xFFFF6B3D)],
    [Color(0xFFFF375F), Color(0xFFFF6482)],
    [Color(0xFF40C8E0), Color(0xFF30B0C7)],
  ];

  @override
  Widget build(BuildContext context) {
    final text = (name ?? '').toString();
    final pair = _pairs[text.codeUnits.fold<int>(0, (a, b) => a + b) % _pairs.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: pair),
      ),
      child: Text(
        initials(text),
        style: TextStyle(
          fontFamily: Txt.font, fontFamilyFallback: Txt.fallback,
          color: CupertinoColors.white,
          fontWeight: FontWeight.w600,
          fontSize: size * 0.38,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

class PersonLine extends StatelessWidget {
  const PersonLine({super.key, required this.name, this.detail, this.trailing, this.size = 36, this.badge});

  final dynamic name;
  final Widget? badge;
  final String? detail;
  final Widget? trailing;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Avatar(name, size: size),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      (name ?? '').toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Txt.subhead.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (badge != null) ...[const SizedBox(width: 7), badge!],
                ],
              ),
              if (detail != null)
                Tx(detail!, maxLines: 2, overflow: TextOverflow.ellipsis, style: Txt.footnote),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

class RouteLine extends StatelessWidget {
  const RouteLine({super.key, required this.origin, required this.destination});

  final dynamic origin;
  final dynamic destination;

  Widget dot(bool filled) {
    return Container(
      width: 11,
      height: 11,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? Palette.tint : Palette.card,
        border: Border.all(color: Palette.tint, width: 2.5),
      ),
    );
  }

  Widget place(dynamic text) {
    return SizedBox(
      height: 24,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          placeName(text),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Txt.headline,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 14,
          child: Column(
            children: [
              SizedBox(height: 24, child: Center(child: dot(false))),
              Container(width: 2, height: 10, color: Palette.separator),
              SizedBox(height: 24, child: Center(child: dot(true))),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              place(origin),
              const SizedBox(height: 10),
              place(destination),
            ],
          ),
        ),
      ],
    );
  }
}

// Card that shows one trip: route, time, seats and price.
class TripCard extends StatelessWidget {
  const TripCard({
    super.key,
    required this.departure,
    required this.origin,
    required this.destination,
    this.topRight,
    this.footer,
    this.onTap,
    this.children = const <Widget>[],
  });

  final dynamic departure;
  final dynamic origin;
  final dynamic destination;
  final Widget? topRight;
  final Widget? footer;
  final VoidCallback? onTap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return CardBox(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(fmtTime(departure), style: Txt.title2),
                    const SizedBox(height: 1),
                    Text(fmtDay(departure), style: Txt.subheadSecondary),
                  ],
                ),
              ),
              if (topRight != null) topRight!,
            ],
          ),
          const SizedBox(height: 14),
          RouteLine(origin: origin, destination: destination),
          if (footer != null) ...[
            const SizedBox(height: 14),
            const Hairline(indent: 0),
            const SizedBox(height: 12),
            footer!,
          ],
          ...children,
        ],
      ),
    );
  }
}

// Shows a share of the trip cost in SAR.
class Price extends StatelessWidget {
  const Price(this.amount, {super.key, this.note});

  final dynamic amount;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(money(amount), style: Txt.title3),
        if (note != null) Tx(note!, style: Txt.caption),
      ],
    );
  }
}

// Text field in the app style.
class Input extends StatelessWidget {
  const Input(
    this.controller,
    this.placeholder, {
    super.key,
    this.label,
    this.keyboard,
    this.obscure = false,
    this.maxLines = 1,
  });

  final TextEditingController controller;
  final String placeholder;
  final String? label;
  final TextInputType? keyboard;
  final bool obscure;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return CupertinoTextField(
      controller: controller,
      placeholder: tr(placeholder),
      keyboardType: keyboard,
      obscureText: obscure,
      maxLines: obscure ? 1 : maxLines,
      decoration: null,
      clearButtonMode: OverlayVisibilityMode.editing,
      padding: EdgeInsetsDirectional.fromSTEB(label == null ? 16 : 0, 13, 16, 13),
      style: Txt.body,
      placeholderStyle: Txt.body.copyWith(color: Palette.tertiary),
      prefix: label == null
          ? null
          : Padding(
              padding: const EdgeInsetsDirectional.only(start: 16),
              child: SizedBox(width: 118, child: Tx(label!, style: Txt.body)),
            ),
    );
  }
}

class CountStepper extends StatelessWidget {
  const CountStepper({super.key, required this.value, required this.min, required this.max, required this.onChanged});

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  Widget button(IconData icon, VoidCallback? onPressed) {
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      minimumSize: const Size(40, 32),
      onPressed: onPressed,
      child: Icon(icon, size: 18, color: onPressed == null ? Palette.tertiary : Palette.label),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$value', style: Txt.headline),
        const SizedBox(width: 10),
        Container(
          decoration: BoxDecoration(color: Palette.fill, borderRadius: BorderRadius.circular(9)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              button(CupertinoIcons.minus, value > min ? () => onChanged(value - 1) : null),
              Container(width: 0.5, height: 18, color: Palette.separator),
              button(CupertinoIcons.plus, value < max ? () => onChanged(value + 1) : null),
            ],
          ),
        ),
      ],
    );
  }
}

class Choice<T> {
  const Choice(this.label, this.value, {this.destructive = false});

  final String label;
  final T value;
  final bool destructive;
}

Future<T?> pickChoice<T>(
  BuildContext context, {
  String? title,
  String? message,
  required List<Choice<T>> choices,
}) {
  return showCupertinoModalPopup<T>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: title == null ? null : Tx(title),
      message: message == null ? null : Tx(message),
      actions: [
        for (final c in choices)
          CupertinoActionSheetAction(
            isDestructiveAction: c.destructive,
            onPressed: () => Navigator.pop(ctx, c.value),
            child: Tx(c.label),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        isDefaultAction: true,
        onPressed: () => Navigator.pop(ctx),
        child: const Tx('Cancel'),
      ),
    ),
  );
}

Future<Campus?> pickCampus(BuildContext context) {
  return pickChoice<Campus>(
    context,
    title: 'Campus',
    choices: [
      for (final c in campuses) Choice<Campus>(c.name, c),
    ],
  );
}

Future<District?> pickDistrict(BuildContext context, {String title = 'District'}) {
  return Navigator.push<District>(context, pageRoute<District>(DistrictPickScreen(title: title)));
}

class DistrictPickScreen extends StatefulWidget {
  const DistrictPickScreen({super.key, required this.title});

  final String title;

  @override
  State<DistrictPickScreen> createState() => _DistrictPickScreenState();
}

class _DistrictPickScreenState extends State<DistrictPickScreen> {
  final query = TextEditingController();
  bool loading = false;

  @override
  void initState() {
    super.initState();
    if (districts.isEmpty) {
      load();
    }
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() => loading = true);
    await loadDistricts();
    if (mounted) {
      setState(() => loading = false);
    }
  }

  Widget note(String text) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Tx(text, textAlign: TextAlign.center, style: Txt.subheadSecondary),
    );
  }

  Widget row(District d) {
    return Pressable(
      onTap: () => Navigator.pop(context, d),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Expanded(child: Text(d.label, style: Txt.body)),
            const SizedBox(width: 12),
            Text(isArabic ? d.name : d.nameAr, style: Txt.footnote),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final found = findDistricts(query.text);
    Widget body;
    if (loading) {
      body = const Center(child: CupertinoActivityIndicator());
    } else if (districts.isEmpty) {
      body = note('The district list could not be loaded. Check your connection and try again.');
    } else if (found.isEmpty) {
      body = note('No district found. Try another spelling.');
    } else {
      body = ListView.separated(
        itemCount: found.length,
        separatorBuilder: (ctx, i) => const Hairline(),
        itemBuilder: (ctx, i) => row(found[i]),
      );
    }
    return Scaffold(
      backgroundColor: Palette.background,
      appBar: CupertinoNavigationBar(
        middle: Tx(widget.title),
        backgroundColor: Palette.bar,
        transitionBetweenRoutes: false,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: CupertinoSearchTextField(
              controller: query,
              placeholder: tr('Search districts'),
              autofocus: true,
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 20,
      constraints: const BoxConstraints(minWidth: 20),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: Palette.red, borderRadius: BorderRadius.circular(10)),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: Txt.caption.copyWith(color: CupertinoColors.white, fontWeight: FontWeight.w600, height: 1.1),
      ),
    );
  }
}

class RatingBadge extends StatelessWidget {
  const RatingBadge({super.key, required this.average, required this.count});

  final dynamic average;
  final dynamic count;

  @override
  Widget build(BuildContext context) {
    final c = count;
    final a = average;
    final total = c is num ? c.toInt() : 0;
    final value = a is num ? a.toDouble() : double.tryParse('${a ?? ''}');
    if (total < 1 || value == null) {
      return Tx('New', style: Txt.caption.copyWith(color: Palette.secondary));
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(CupertinoIcons.star_fill, size: 12, color: Palette.orange),
        const SizedBox(width: 3),
        Text('${value.toStringAsFixed(1)} ($total)', style: Txt.caption.copyWith(color: Palette.secondary)),
      ],
    );
  }
}

class RatingInput {
  const RatingInput(this.stars, this.comment);

  final int stars;
  final String? comment;
}

Future<RatingInput?> askRating(BuildContext context, {required String title, required String name}) {
  return showCupertinoModalPopup<RatingInput>(
    context: context,
    builder: (_) => RatingSheet(title: title, name: name),
  );
}

class RatingSheet extends StatefulWidget {
  const RatingSheet({super.key, required this.title, required this.name});

  final String title;
  final String name;

  @override
  State<RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends State<RatingSheet> {
  final comment = TextEditingController();
  int stars = 0;

  @override
  void dispose() {
    comment.dispose();
    super.dispose();
  }

  void send() {
    final text = comment.text.trim();
    Navigator.pop(context, RatingInput(stars, text.isEmpty ? null : text));
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: Container(
          decoration: const BoxDecoration(
            color: Palette.background,
            borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Tx(widget.title, textAlign: TextAlign.center, style: Txt.headline),
                  const SizedBox(height: 4),
                  Text(widget.name, textAlign: TextAlign.center, style: Txt.subheadSecondary),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 1; i <= 5; i++)
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          minimumSize: const Size(44, 44),
                          onPressed: () => setState(() => stars = i),
                          child: Icon(
                            i <= stars ? CupertinoIcons.star_fill : CupertinoIcons.star,
                            size: 34,
                            color: Palette.orange,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Section(children: [Input(comment, 'Comment (optional)')]),
                  PrimaryButton('Send Rating', icon: CupertinoIcons.star_fill, onPressed: stars == 0 ? null : send),
                  CupertinoButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Tx('Not Now'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ReportInput {
  const ReportInput(this.reason, this.details);

  final String reason;
  final String? details;
}

Future<ReportInput?> askReport(BuildContext context, {required String title}) async {
  final reason = await pickChoice<String>(
    context,
    title: title,
    message: 'Only the administrators will see this report.',
    choices: [
      for (final r in reportReasons) Choice<String>(r, r),
    ],
  );
  if (reason == null || !context.mounted) return null;
  final other = reason == 'Other';
  final details = await askText(
    context,
    title: reason,
    message: other ? 'Describe what happened.' : 'You can add details. This is optional.',
    label: 'Details',
    action: 'Send',
    mustFill: other,
    lines: 4,
  );
  if (details == null) return null;
  return ReportInput(reason, details.isEmpty ? null : details);
}

class DirectionSwitch extends StatelessWidget {
  const DirectionSwitch({super.key, required this.toCampus, required this.onChanged});

  final bool toCampus;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: CupertinoSlidingSegmentedControl<bool>(
        groupValue: toCampus,
        children: const <bool, Widget>{
          true: Padding(
            padding: EdgeInsets.symmetric(vertical: 7),
            child: Tx('To Campus', style: Txt.subhead),
          ),
          false: Padding(
            padding: EdgeInsets.symmetric(vertical: 7),
            child: Tx('From Campus', style: Txt.subhead),
          ),
        },
        onValueChanged: (value) {
          if (value != null) onChanged(value);
        },
      ),
    );
  }
}

Future<DateTime?> pickDateTime(
  BuildContext context, {
  required CupertinoDatePickerMode mode,
  required DateTime initial,
  DateTime? minimum,
  DateTime? maximum,
  int minuteInterval = 1,
  String title = '',
}) {
  var value = initial;
  return showCupertinoModalPopup<DateTime>(
    context: context,
    builder: (ctx) => Material(
      type: MaterialType.transparency,
      child: Container(
        decoration: const BoxDecoration(
          color: Palette.card,
          borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 50,
                child: Row(
                  children: [
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Tx('Cancel'),
                    ),
                    Expanded(child: Tx(title, textAlign: TextAlign.center, style: Txt.headline)),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      onPressed: () => Navigator.pop(ctx, value),
                      child: const Tx('Done', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
              const Hairline(indent: 0),
              SizedBox(
                height: 230,
                child: CupertinoDatePicker(
                  mode: mode,
                  initialDateTime: initial,
                  minimumDate: minimum,
                  maximumDate: maximum,
                  minuteInterval: minuteInterval,
                  onDateTimeChanged: (d) => value = d,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> showError(BuildContext context, String message, {String? detail}) {
  return showCupertinoDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => CupertinoAlertDialog(
      title: Tx(message),
      content: detail == null ? null : Padding(padding: const EdgeInsets.only(top: 4), child: Tx(detail)),
      actions: [
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Tx('OK'),
        ),
      ],
    ),
  );
}

void showDone(BuildContext context, String text) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(builder: (_) => _Hud(text: text, onFinished: () => entry.remove()));
  overlay.insert(entry);
}

class _Hud extends StatefulWidget {
  const _Hud({required this.text, required this.onFinished});

  final String text;
  final VoidCallback onFinished;

  @override
  State<_Hud> createState() => _HudState();
}

class _HudState extends State<_Hud> {
  double opacity = 0;
  final timers = <Timer>[];

  @override
  void initState() {
    super.initState();
    timers.add(Timer(const Duration(milliseconds: 16), () {
      if (mounted) setState(() => opacity = 1);
    }));
    timers.add(Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => opacity = 0);
    }));
    timers.add(Timer(const Duration(milliseconds: 1800), widget.onFinished));
  }

  @override
  void dispose() {
    for (final t in timers) {
      t.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: AnimatedOpacity(
            opacity: opacity,
            duration: const Duration(milliseconds: 220),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Container(
                  width: 190,
                  padding: const EdgeInsets.fromLTRB(18, 24, 18, 20),
                  color: const Color(0xE6F2F2F7),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(CupertinoIcons.checkmark_alt, size: 46, color: Color(0xCC000000)),
                      const SizedBox(height: 10),
                      Tx(
                        widget.text,
                        textAlign: TextAlign.center,
                        style: Txt.subhead.copyWith(fontWeight: FontWeight.w600, color: const Color(0xCC000000)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void showMessage(BuildContext context, String text, {bool error = false}) {
  if (error) {
    showError(context, text);
  } else {
    showDone(context, text);
  }
}

Future<bool> runAction(BuildContext context, Future<dynamic> Function() action, {String? success}) async {
  try {
    await action();
    if (context.mounted && success != null) {
      showDone(context, success);
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      await showError(context, errorText(e));
    }
    return false;
  }
}

Future<void> chooseLanguage(BuildContext context) async {
  final code = await pickChoice<String>(
    context,
    title: 'Language',
    choices: const [
      Choice<String>('English', 'en'),
      Choice<String>('العربية', 'ar'),
    ],
  );
  if (code == null || code == language.value) return;
  await setLanguage(code);
}

class LanguageButton extends StatelessWidget {
  const LanguageButton({super.key});

  @override
  Widget build(BuildContext context) {
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      onPressed: () => setLanguage(isArabic ? 'en' : 'ar'),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(CupertinoIcons.globe, size: 18),
          const SizedBox(width: 6),
          Text(isArabic ? 'English' : 'العربية'),
        ],
      ),
    );
  }
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String body, {
  String action = 'OK',
  bool destructive = false,
}) async {
  final result = await showCupertinoDialog<bool>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: Tx(title),
      content: Padding(padding: const EdgeInsets.only(top: 4), child: Tx(body)),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Tx('Cancel')),
        CupertinoDialogAction(
          isDefaultAction: !destructive,
          isDestructiveAction: destructive,
          onPressed: () => Navigator.pop(ctx, true),
          child: Tx(action),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<String?> askText(
  BuildContext context, {
  required String title,
  String label = '',
  String initial = '',
  String action = 'OK',
  bool mustFill = false,
  String? message,
  TextInputType? keyboard,
  int lines = 1,
}) {
  final controller = TextEditingController(text: initial);
  return showCupertinoDialog<String>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: Tx(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (message != null) Padding(padding: const EdgeInsets.only(top: 4), child: Tx(message)),
          const SizedBox(height: 12),
          CupertinoTextField(
            controller: controller,
            placeholder: tr(label),
            autofocus: true,
            keyboardType: keyboard,
            minLines: 1,
            maxLines: lines,
          ),
        ],
      ),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Tx('Cancel')),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () {
            final value = controller.text.trim();
            if (mustFill && value.isEmpty) return;
            Navigator.pop(ctx, value);
          },
          child: Tx(action),
        ),
      ],
    ),
  );
}

Route<T> pageRoute<T>(Widget page) => CupertinoPageRoute<T>(builder: (_) => page);

List<Widget> suspendedNotice() {
  if (!Me.suspended) return const <Widget>[];
  return const [
    CardBox(
      child: Row(
        children: [
          IconTile(icon: CupertinoIcons.exclamationmark_triangle_fill, color: Palette.red),
          SizedBox(width: 12),
          Expanded(
            child: Tx(
              'Your account is suspended. You can see your trips, but you cannot book or drive.',
              style: Txt.subhead,
            ),
          ),
        ],
      ),
    ),
  ];
}

Future<Photo?> pickPhoto(BuildContext context) async {
  var source = ImageSource.gallery;
  if (!kIsWeb) {
    final choice = await pickChoice<ImageSource>(
      context,
      choices: const [
        Choice<ImageSource>('Take Photo', ImageSource.camera),
        Choice<ImageSource>('Choose Photo', ImageSource.gallery),
      ],
    );
    if (choice == null) return null;
    source = choice;
  }
  try {
    final file = await ImagePicker().pickImage(source: source, maxWidth: 2000, maxHeight: 2000, imageQuality: 85);
    if (file == null) return null;
    final photo = photoFromBytes(await file.readAsBytes());
    if (photo == null) {
      if (context.mounted) await showError(context, 'Choose a JPG or PNG photo.');
      return null;
    }
    if (photo.bytes.length > maxPhotoBytes) {
      if (context.mounted) await showError(context, 'The photo is larger than 5 MB.');
      return null;
    }
    return photo;
  } catch (e) {
    if (context.mounted) await showError(context, errorText(e));
    return null;
  }
}

class PhotoField extends StatelessWidget {
  const PhotoField({super.key, required this.title, required this.photo, required this.onChanged});

  final String title;
  final Photo? photo;
  final ValueChanged<Photo> onChanged;

  Future<void> choose(BuildContext context) async {
    final picked = await pickPhoto(context);
    if (picked != null) {
      onChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = photo;
    return Pressable(
      onTap: () => choose(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: current == null
                  ? Container(
                      width: 56,
                      height: 56,
                      color: Palette.fill,
                      child: const Icon(CupertinoIcons.camera_fill, size: 24, color: Palette.gray),
                    )
                  : Image.memory(current.bytes, width: 56, height: 56, fit: BoxFit.cover),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tx(title, style: Txt.body),
                  const SizedBox(height: 2),
                  Tx(current == null ? 'Add a clear photo' : 'Photo added. Tap to change.', style: Txt.footnote),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              current == null ? CupertinoIcons.plus_circle_fill : CupertinoIcons.checkmark_circle_fill,
              size: 24,
              color: current == null ? Palette.tint : Palette.green,
            ),
          ],
        ),
      ),
    );
  }
}

class DocumentThumb extends StatefulWidget {
  const DocumentThumb({super.key, required this.label, required this.path, required this.owner});

  final String label;
  final dynamic path;
  final dynamic owner;

  @override
  State<DocumentThumb> createState() => _DocumentThumbState();
}

class _DocumentThumbState extends State<DocumentThumb> {
  Uint8List? bytes;
  String? problem;

  @override
  void initState() {
    super.initState();
    final path = (widget.path ?? '').toString();
    if (path.isEmpty) {
      problem = 'No photo';
    } else if (!documentBelongsTo(path, widget.owner)) {
      problem = 'Wrong file';
    } else {
      load(path);
    }
  }

  Future<void> load(String path) async {
    try {
      final data = await downloadDocument(path);
      if (mounted) setState(() => bytes = data);
    } catch (_) {
      if (mounted) setState(() => problem = 'No photo');
    }
  }

  void open() {
    final data = bytes;
    if (data == null) return;
    Navigator.push(context, pageRoute<void>(PhotoViewer(title: widget.label, bytes: data)));
  }

  @override
  Widget build(BuildContext context) {
    final data = bytes;
    Widget inside;
    if (data != null) {
      inside = Image.memory(data, fit: BoxFit.cover);
    } else if (problem != null) {
      inside = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(CupertinoIcons.photo, size: 26, color: Palette.tertiary),
          const SizedBox(height: 4),
          Tx(problem!, style: Txt.caption),
        ],
      );
    } else {
      inside = const Center(child: CupertinoActivityIndicator());
    }
    return GestureDetector(
      onTap: open,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1.5,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ColoredBox(color: Palette.fill, child: inside),
            ),
          ),
          const SizedBox(height: 5),
          Tx(widget.label, style: Txt.footnote),
        ],
      ),
    );
  }
}

class PhotoViewer extends StatelessWidget {
  const PhotoViewer({super.key, required this.title, required this.bytes});

  final String title;
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CupertinoColors.black,
      appBar: CupertinoNavigationBar(
        middle: Tx(title),
        backgroundColor: Palette.bar,
        transitionBetweenRoutes: false,
      ),
      body: SafeArea(
        child: InteractiveViewer(
          maxScale: 6,
          child: Center(child: Image.memory(bytes)),
        ),
      ),
    );
  }
}
