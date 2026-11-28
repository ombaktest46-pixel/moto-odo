import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/asset_registry.dart';
import '../../core/formatters.dart';
import '../../theme/app_theme.dart';
import '../../widgets/animations/service_alert_pulse.dart';
import '../../widgets/odo_empty_state.dart';
import '../../widgets/odo_svg_icon.dart';

Future<void> showMaintenanceSheet(
  BuildContext context,
  AppState state, {
  String? initialSelectedId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    builder: (BuildContext ctx) => MaintenanceSheet(
      state: state,
      initialSelectedId: initialSelectedId,
    ),
  );
}

class MaintenanceSheet extends StatefulWidget {
  const MaintenanceSheet({
    super.key,
    required this.state,
    this.initialSelectedId,
  });

  final AppState state;
  final String? initialSelectedId;

  @override
  State<MaintenanceSheet> createState() => _MaintenanceSheetState();
}

class _MaintenanceSheetState extends State<MaintenanceSheet> {
  bool _onlyActive = false;

  Future<void> _openItemEditor(MaintenanceItem item) async {
    final TextEditingController intervalCtrl = TextEditingController(
      text: item.intervalKm.round().toString(),
    );
    final TextEditingController lastKmCtrl = TextEditingController(
      text: OdoFormatters.formatDecimal(item.lastServiceKm, decimals: 1),
    );
    final TextEditingController noteCtrl =
        TextEditingController(text: item.note);
    bool enabled = item.enabled;

    final String? action = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setModalState) {
          return AlertDialog(
            title: Row(
              children: <Widget>[
                OdoSvgIcon(item.iconAsset, size: 22.0, color: item.accentColor),
                const SizedBox(width: AppSpacing.s8),
                Expanded(
                  child: Text(
                    item.name,
                    style: AppTypography.titleLarge.copyWith(fontSize: 18.0),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Aktifkan pengingat'),
                    value: enabled,
                    onChanged: (bool v) => setModalState(() => enabled = v),
                  ),
                  const SizedBox(height: AppSpacing.s8),
                  TextField(
                    controller: intervalCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Interval servis (km)',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s12),
                  TextField(
                    controller: lastKmCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Odometer servis terakhir (km)',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s12),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Catatan spesifikasi (opsional)',
                      hintText: 'Mis. SAE 10W-40 0,8L',
                    ),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal'),
              ),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(ctx, 'serviced_now'),
                icon: const OdoSvgIcon(
                  AssetRegistry.genCheck,
                  size: 16.0,
                  color: AppColors.active,
                ),
                label: const Text('Sudah Servis'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, 'save'),
                child: const Text('Simpan'),
              ),
            ],
          );
        },
      ),
    );

    if (action == 'serviced_now') {
      await widget.state.markMaintenanceServiced(
        item.id,
        note: noteCtrl.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${item.name} ditandai sudah diservis pada ${OdoFormatters.formatDistanceKm(widget.state.totalKm)}.',
            ),
          ),
        );
      }
    } else if (action == 'save') {
      final double? interval =
          OdoFormatters.parseFlexibleDouble(intervalCtrl.text);
      final double? lastKm =
          OdoFormatters.parseFlexibleDouble(lastKmCtrl.text);
      if (interval != null && interval > 0 && lastKm != null && lastKm >= 0) {
        await widget.state.updateMaintenanceItem(
          item.copyWith(
            intervalKm: interval,
            lastServiceKm: lastKm,
            enabled: enabled,
            note: noteCtrl.text.trim(),
          ),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialSelectedId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final MaintenanceItem item in widget.state.maintenance) {
          if (item.id == widget.initialSelectedId) {
            _openItemEditor(item);
            break;
          }
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (BuildContext context, Widget? _) {
        final bool miles = widget.state.settings.useMiles;
        final bool reduceMotion = AppMotion.shouldReduce(
          context,
          userPreference: widget.state.settings.reduceMotion,
        );
        final List<MaintenanceItem> allItems = widget.state.maintenance;
        final List<MaintenanceItem> visibleItems = _onlyActive
            ? allItems.where((MaintenanceItem m) => m.enabled).toList()
            : allItems;

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.90,
          minChildSize: 0.60,
          maxChildSize: 0.96,
          builder: (BuildContext context, ScrollController scrollController) {
            return ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(
                AppLayout.gutter,
                AppSpacing.s16,
                AppLayout.gutter,
                AppSpacing.s24,
              ),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    OdoIconButton(
                      iconAsset: AssetRegistry.navBack,
                      tooltip: 'Tutup Perawatan',
                      onPressed: () => Navigator.pop(context),
                    ),
                    const SizedBox(width: AppSpacing.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Text(
                            'Perawatan Motor',
                            style: AppTypography.titleLarge,
                          ),
                          Text(
                            'Odometer saat ini ${OdoFormatters.formatDistanceKm(widget.state.totalKm, miles: miles)}',
                            style: AppTypography.labelMedium,
                          ),
                        ],
                      ),
                    ),
                    OdoIconButton(
                      iconAsset: AssetRegistry.genNotification,
                      tooltip: widget.state.settings.serviceNotifications
                          ? 'Pengingat aktif'
                          : 'Pengingat nonaktif',
                      iconColor: widget.state.settings.serviceNotifications
                          ? AppColors.active
                          : AppColors.muted,
                      onPressed: () {
                        widget.state.updateSettings(
                          widget.state.settings.copyWith(
                            serviceNotifications:
                                !widget.state.settings.serviceNotifications,
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s12),
                Row(
                  children: <Widget>[
                    FilterChip(
                      selected: !_onlyActive,
                      label: const Text('Semua (12)'),
                      selectedColor: AppColors.primary,
                      onSelected: (_) => setState(() => _onlyActive = false),
                    ),
                    const SizedBox(width: AppSpacing.s8),
                    FilterChip(
                      selected: _onlyActive,
                      label: const Text('Pengingat Aktif'),
                      selectedColor: AppColors.primary,
                      onSelected: (_) => setState(() => _onlyActive = true),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s12),
                if (visibleItems.isEmpty)
                  Container(
                    decoration: AppDecorations.surfaceTile(
                      borderRadius: AppRadius.panelBorder,
                    ),
                    child: OdoEmptyState(
                      stateKey: 'no_maintenance',
                      onAction: () {
                        setState(() => _onlyActive = false);
                        widget.state.resetMaintenanceDefaults();
                      },
                    ),
                  )
                else
                  ...visibleItems.map((MaintenanceItem item) {
                    final MaintenanceUrgency urg =
                        item.urgency(widget.state.totalKm);
                    final double wear =
                        item.wearFraction(widget.state.totalKm);
                    final Color barColor = urg == MaintenanceUrgency.overdue
                        ? AppColors.danger
                        : (urg == MaintenanceUrgency.dueSoon
                            ? AppColors.warning
                            : AppColors.active);

                    return Container(
                      margin: const EdgeInsets.only(bottom: AppSpacing.s8),
                      decoration: AppDecorations.surfaceTile(
                        borderRadius: AppRadius.tileBorder,
                      ),
                      child: InkWell(
                        onTap: () => _openItemEditor(item),
                        borderRadius: AppRadius.tileBorder,
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.s12),
                          child: Column(
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Container(
                                    width: 40.0,
                                    height: 40.0,
                                    decoration: BoxDecoration(
                                      color: AppColors.surface2,
                                      borderRadius: AppRadius.smallBorder,
                                    ),
                                    child: Center(
                                      child: OdoSvgIcon(
                                        item.iconAsset,
                                        size: 22.0,
                                        color: item.accentColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.s12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Row(
                                          children: <Widget>[
                                            Flexible(
                                              child: Text(
                                                item.name,
                                                style:
                                                    AppTypography.titleMedium,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (urg !=
                                                MaintenanceUrgency.safe) ...<Widget>[
                                              const SizedBox(width: 6.0),
                                              ServiceAlertPulse(
                                                urgent: urg ==
                                                    MaintenanceUrgency.overdue,
                                                reduceMotion: reduceMotion,
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 2.0),
                                        Text(
                                          'Interval ${OdoFormatters.formatDistanceKm(item.intervalKm, miles: miles, decimals: 0)} • ${item.statusText(widget.state.totalKm, miles: miles)}',
                                          style: AppTypography.labelSmall
                                              .copyWith(
                                            color: urg ==
                                                    MaintenanceUrgency.overdue
                                                ? AppColors.danger
                                                : AppColors.secondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Tooltip(
                                    message: 'Tandai sudah diservis',
                                    child: IconButton(
                                      onPressed: () => widget.state
                                          .markMaintenanceServiced(item.id),
                                      icon: const OdoSvgIcon(
                                        AssetRegistry.genCheck,
                                        size: 20.0,
                                        color: AppColors.active,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.s8),
                              ClipRRect(
                                borderRadius: AppRadius.pillBorder,
                                child: LinearProgressIndicator(
                                  value: item.enabled ? wear : 0.0,
                                  minHeight: 5.0,
                                  backgroundColor: AppColors.surface2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    barColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            );
          },
        );
      },
    );
  }
}
