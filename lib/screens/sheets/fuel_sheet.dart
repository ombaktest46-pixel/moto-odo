import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/asset_registry.dart';
import '../../core/formatters.dart';
import '../../theme/app_theme.dart';
import '../../widgets/animations/fuel_level_anim.dart';
import '../../widgets/odo_empty_state.dart';
import '../../widgets/odo_svg_icon.dart';

Future<void> showFuelSheet(BuildContext context, AppState state) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    builder: (BuildContext ctx) => FuelSheet(state: state),
  );
}

class FuelSheet extends StatefulWidget {
  const FuelSheet({super.key, required this.state});

  final AppState state;

  @override
  State<FuelSheet> createState() => _FuelSheetState();
}

class _FuelSheetState extends State<FuelSheet> {
  final TextEditingController _tourDistanceCtrl =
      TextEditingController(text: '120');

  @override
  void dispose() {
    _tourDistanceCtrl.dispose();
    super.dispose();
  }

  Future<void> _openAddFuelDialog() async {
    final TextEditingController litersCtrl = TextEditingController(text: '3,5');
    final TextEditingController priceCtrl = TextEditingController(
      text: widget.state.settings.defaultFuelPriceRp.round().toString(),
    );
    final TextEditingController odoCtrl = TextEditingController(
      text: OdoFormatters.formatDecimal(widget.state.totalKm, decimals: 1),
    );
    final TextEditingController noteCtrl = TextEditingController();
    bool fullTank = true;

    final bool? save = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setModalState) {
          return AlertDialog(
            title: const Text('Catat Pengisian BBM'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TextField(
                    controller: litersCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Jumlah liter (L)',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s12),
                  TextField(
                    controller: priceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Harga per liter (Rp)',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s12),
                  TextField(
                    controller: odoCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Odometer saat isi (km)',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Isi penuh (Full tank)'),
                    value: fullTank,
                    onChanged: (bool v) => setModalState(() => fullTank = v),
                  ),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Catatan SPBU / RON (opsional)',
                    ),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Simpan'),
              ),
            ],
          );
        },
      ),
    );

    if (save == true) {
      final double? liters =
          OdoFormatters.parseFlexibleDouble(litersCtrl.text);
      final double? price = OdoFormatters.parseFlexibleDouble(priceCtrl.text);
      final double? odo = OdoFormatters.parseFlexibleDouble(odoCtrl.text);
      if (liters != null &&
          liters > 0 &&
          price != null &&
          price >= 0 &&
          odo != null &&
          odo >= 0) {
        await widget.state.addFuelLog(
          liters: liters,
          pricePerLiterRp: price,
          odometerKm: odo,
          fullTank: fullTank,
          note: noteCtrl.text,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (BuildContext context, Widget? _) {
        final bool reduceMotion = AppMotion.shouldReduce(
          context,
          userPreference: widget.state.settings.reduceMotion,
        );
        final double eff = widget.state.averageEfficiencyKmPerL;
        final double level = widget.state.estimatedFuelLevelFraction;
        final double tourKm =
            OdoFormatters.parseFlexibleDouble(_tourDistanceCtrl.text) ?? 0.0;
        final double neededLiters = eff > 0 ? tourKm / eff : 0.0;
        final double estimatedCost =
            neededLiters * widget.state.settings.defaultFuelPriceRp;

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
                      tooltip: 'Tutup Bensin & Konsumsi',
                      onPressed: () => Navigator.pop(context),
                    ),
                    const SizedBox(width: AppSpacing.s12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Bensin & Konsumsi',
                            style: AppTypography.titleLarge,
                          ),
                          Text(
                            'Efisiensi km/L, log SPBU, dan kalkulator rute',
                            style: AppTypography.labelMedium,
                          ),
                        ],
                      ),
                    ),
                    OdoIconButton(
                      iconAsset: AssetRegistry.genAdd,
                      tooltip: 'Tambah catatan isi BBM',
                      iconColor: AppColors.active,
                      onPressed: _openAddFuelDialog,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s16),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.s16),
                  decoration: AppDecorations.glassPanel(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const OdoSvgIcon(
                            AssetRegistry.fuelPump,
                            size: 20.0,
                            color: AppColors.accent,
                          ),
                          const SizedBox(width: AppSpacing.s8),
                          Expanded(
                            child: Text(
                              'Estimasi Sisa Tangki (${OdoFormatters.formatDecimal(widget.state.settings.tankCapacityLiters, decimals: 1)} L)',
                              style: AppTypography.labelMedium,
                            ),
                          ),
                          Text(
                            '${(level * 100).round()}%',
                            style: AppTypography.numericSmall.copyWith(
                              color: AppColors.text,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.s12),
                      FuelLevelAnim(
                        levelFraction: level,
                        reduceMotion: reduceMotion,
                        height: 10.0,
                      ),
                      const SizedBox(height: AppSpacing.s16),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _FuelSummaryItem(
                              iconAsset: AssetRegistry.fuelEfficiency,
                              label: 'Konsumsi',
                              value:
                                  '${OdoFormatters.formatDecimal(eff, decimals: 1)} km/L',
                            ),
                          ),
                          Expanded(
                            child: _FuelSummaryItem(
                              iconAsset: AssetRegistry.fuelDrop,
                              label: 'Sisa Jarak',
                              value: OdoFormatters.formatDistanceKm(
                                level *
                                    widget.state.settings.tankCapacityLiters *
                                    eff,
                                decimals: 0,
                              ),
                            ),
                          ),
                          Expanded(
                            child: _FuelSummaryItem(
                              iconAsset: AssetRegistry.fuelWallet,
                              label: 'Total Biaya',
                              value: OdoFormatters.formatRupiah(
                                widget.state.totalFuelSpendRp,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.s12),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.s16),
                  decoration: AppDecorations.surfaceTile(
                    borderRadius: AppRadius.panelBorder,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const OdoSvgIcon(
                            AssetRegistry.fuelCalculator,
                            size: 20.0,
                            color: AppColors.info,
                          ),
                          const SizedBox(width: AppSpacing.s8),
                          const Text(
                            'Kalkulator Touring',
                            style: AppTypography.titleMedium,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.s12),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: _tourDistanceCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                labelText: 'Rencana jarak tempuh (km)',
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.s12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: <Widget>[
                              Text(
                                '${OdoFormatters.formatDecimal(neededLiters, decimals: 2)} L',
                                style: AppTypography.numericMedium.copyWith(
                                  color: AppColors.active,
                                ),
                              ),
                              Text(
                                OdoFormatters.formatRupiah(estimatedCost),
                                style: AppTypography.labelSmall.copyWith(
                                  color: AppColors.secondary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.s16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    const Text(
                      'Riwayat Pengisian BBM',
                      style: AppTypography.titleMedium,
                    ),
                    TextButton.icon(
                      onPressed: _openAddFuelDialog,
                      icon: const OdoSvgIcon(
                        AssetRegistry.genAdd,
                        size: 16.0,
                        color: AppColors.active,
                      ),
                      label: const Text('Catat BBM'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s8),
                if (widget.state.fuelLogs.isEmpty)
                  Container(
                    decoration: AppDecorations.surfaceTile(
                      borderRadius: AppRadius.panelBorder,
                    ),
                    child: OdoEmptyState(
                      stateKey: 'no_fuel_logs',
                      onAction: _openAddFuelDialog,
                    ),
                  )
                else
                  ...widget.state.fuelLogs.map((FuelLogEntry entry) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: AppSpacing.s8),
                      padding: const EdgeInsets.all(AppSpacing.s12),
                      decoration: AppDecorations.surfaceTile(),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 40.0,
                            height: 40.0,
                            decoration: BoxDecoration(
                              color: AppColors.surface2,
                              borderRadius: AppRadius.smallBorder,
                            ),
                            child: const Center(
                              child: OdoSvgIcon(
                                AssetRegistry.fuelReceipt,
                                size: 20.0,
                                color: AppColors.accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.s12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '${OdoFormatters.formatDecimal(entry.liters, decimals: 2)} L • ${OdoFormatters.formatRupiah(entry.totalCostRp)}',
                                  style: AppTypography.titleMedium,
                                ),
                                Text(
                                  '${OdoFormatters.formatShortDate(entry.dateTime)} • Odo ${OdoFormatters.formatDistanceKm(entry.odometerKm)}${entry.note.isEmpty ? '' : ' • ${entry.note}'}',
                                  style: AppTypography.labelSmall,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Hapus catatan BBM',
                            onPressed: () =>
                                widget.state.deleteFuelLog(entry.id),
                            icon: const OdoSvgIcon(
                              AssetRegistry.genDelete,
                              size: 18.0,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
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

class _FuelSummaryItem extends StatelessWidget {
  const _FuelSummaryItem({
    required this.iconAsset,
    required this.label,
    required this.value,
  });

  final String iconAsset;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            OdoSvgIcon(iconAsset, size: 14.0, color: AppColors.secondary),
            const SizedBox(width: 4.0),
            Flexible(
              child: Text(
                label,
                style: AppTypography.labelSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4.0),
        Text(
          value,
          style: AppTypography.numericMedium.copyWith(fontSize: 15.0),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
