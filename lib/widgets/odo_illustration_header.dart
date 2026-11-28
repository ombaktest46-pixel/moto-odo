import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class OdoIllustrationHeader extends StatelessWidget {
  const OdoIllustrationHeader({
    super.key,
    required this.illustrationAsset,
    required this.title,
    required this.subtitle,
    this.contentHeight = AppLayout.subHeaderHeight,
    this.trailing,
    this.badge,
    this.showIllustrations = true,
  });

  final String illustrationAsset;
  final String title;
  final String subtitle;
  final double contentHeight;
  final Widget? trailing;
  final Widget? badge;
  final bool showIllustrations;

  @override
  Widget build(BuildContext context) {
    final double topInset = MediaQuery.viewPaddingOf(context).top > 0
        ? MediaQuery.viewPaddingOf(context).top
        : MediaQuery.paddingOf(context).top;
    final double minTotalHeight = topInset + contentHeight;

    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: double.infinity,
        minHeight: minTotalHeight,
      ),
      child: IntrinsicHeight(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (showIllustrations)
              Positioned.fill(
                child: Image.asset(
                  illustrationAsset,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                ),
              )
            else
              const Positioned.fill(
                child: ColoredBox(color: AppColors.surface),
              ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: <double>[0.0, 0.5, 1.0],
                    colors: <Color>[
                      Color(0x590B1112),
                      Color(0x260B1112),
                      Color(0xFF0B1112),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppLayout.gutter,
                topInset + AppSpacing.s12,
                AppLayout.gutter,
                AppSpacing.s16,
              ),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          if (badge != null) ...<Widget>[
                            badge!,
                            const SizedBox(height: AppSpacing.s8),
                          ],
                          Text(
                            title,
                            style: AppTypography.titleLarge,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: AppSpacing.s4),
                          Text(
                            subtitle,
                            style: AppTypography.labelMedium.copyWith(
                              color: AppColors.secondary,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (trailing != null) ...<Widget>[
                      const SizedBox(width: AppSpacing.s8),
                      trailing!,
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class OdoScrollPage extends StatelessWidget {
  const OdoScrollPage({
    super.key,
    required this.header,
    required this.children,
  });

  final Widget header;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.s24),
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      children: <Widget>[
        header,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppLayout.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    );
  }
}
