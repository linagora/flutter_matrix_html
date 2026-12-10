library flutter_matrix_html;

import 'package:flutter/material.dart';
import 'package:linkfy_text/linkfy_text.dart';
import 'text_parser.dart';

import 'image_properties.dart';
import 'code_block.dart';

class Html extends StatelessWidget {
  Html({
    Key? key,
    required this.data,
    this.padding,
    this.backgroundColor,
    this.defaultTextStyle,
    this.onTapLink,
    this.onTapDownLink,
    this.linkBuilder,
    this.renderNewlines = false,
    this.onImageError,
    this.linkStyle = const TextStyle(
        decoration: TextDecoration.underline,
        color: Colors.blueAccent,
        decorationColor: Colors.blueAccent),
    this.shrinkToFit = false,
    this.onPillTap,
    this.getPillInfo,
    this.imageProperties,
    this.onImageTap,
    this.showImages = true,
    this.getMxcUrl,
    this.maxLines,
    this.emoteSize,
    this.getCodeLanguage,
    this.setCodeLanguage,
    this.inlineSpanEnd,
    this.pillBuilder,
    this.linkTypes,
    this.inlineCodeBackgroundColor,
    this.inlineCodeTextColor,
    this.codeBlockBackgroundColor,
    this.codeBlockBorderColor,
    this.codeBlockTextColor,
    this.codeBlockTheme,
    this.blockquoteBorderColor,
    this.blockquoteTextColor,
  }) : super(key: key);

  final String data;
  final EdgeInsetsGeometry? padding;
  final Color? backgroundColor;
  final TextStyle? defaultTextStyle;
  final OnTapDownLink? onTapDownLink;
  final HtmlLinkBuilder? linkBuilder;
  final OnTapLink? onTapLink;
  final bool renderNewlines;
  final ImageErrorListener? onImageError;
  final TextStyle? linkStyle;
  final bool shrinkToFit;
  final GetMxcUrl? getMxcUrl;
  final int? maxLines;
  final OnPillTap? onPillTap;
  final GetPillInfo? getPillInfo;
  final double? emoteSize;

  /// Properties for the Image widget that gets rendered by the rich text parser
  final ImageProperties? imageProperties;
  final OnImageTap? onImageTap;
  final bool showImages;

  /// Setting and getting code langauge cache
  final SetCodeLanguage? setCodeLanguage;
  final GetCodeLanguage? getCodeLanguage;
  final PillBuilder? pillBuilder;

  final InlineSpan? inlineSpanEnd;

  final List<LinkType>? linkTypes;

  /// Optional colours; when null the built-in rendering is kept.
  final Color? inlineCodeBackgroundColor;
  final Color? inlineCodeTextColor;
  final Color? codeBlockBackgroundColor;
  final Color? codeBlockBorderColor;
  final Color? codeBlockTextColor;

  /// Highlight theme of code blocks (defaults to `monokaiTheme`). The colours
  /// above override its `root` style; a null colour keeps the theme's value.
  final Map<String, TextStyle>? codeBlockTheme;

  final Color? blockquoteBorderColor;
  final Color? blockquoteTextColor;

  @override
  Widget build(BuildContext context) {
    final width = shrinkToFit ? null : MediaQuery.of(context).size.width;

    return Container(
      padding: padding,
      color: backgroundColor,
      width: width,
      child: DefaultTextStyle.merge(
        style: defaultTextStyle ?? DefaultTextStyle.of(context).style,
        child: TextParser(
          linkTypes: linkTypes,
          shrinkToFit: shrinkToFit,
          onTapLink: onTapLink,
          onTapDownLink: onTapDownLink,
          linkBuilder: linkBuilder,
          renderNewlines: renderNewlines,
          html: data,
          onImageError: onImageError,
          linkStyle: linkStyle,
          onPillTap: onPillTap,
          getPillInfo: getPillInfo,
          imageProperties: imageProperties,
          onImageTap: onImageTap,
          showImages: showImages,
          getMxcUrl: getMxcUrl,
          maxLines: maxLines,
          emoteSize: emoteSize,
          defaultTextStyle: defaultTextStyle,
          setCodeLanguage: setCodeLanguage,
          getCodeLanguage: getCodeLanguage,
          inlineSpanEnd: inlineSpanEnd,
          pillBuilder: pillBuilder,
          inlineCodeBackgroundColor: inlineCodeBackgroundColor,
          inlineCodeTextColor: inlineCodeTextColor,
          codeBlockBackgroundColor: codeBlockBackgroundColor,
          codeBlockBorderColor: codeBlockBorderColor,
          codeBlockTextColor: codeBlockTextColor,
          codeBlockTheme: codeBlockTheme,
          blockquoteBorderColor: blockquoteBorderColor,
          blockquoteTextColor: blockquoteTextColor,
        ),
      ),
    );
  }
}
