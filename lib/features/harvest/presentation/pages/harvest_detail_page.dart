import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smartshrimp_app/core/widgets/app_error_state.dart';
import 'package:smartshrimp_app/app/theme/app_theme.dart';
import 'package:smartshrimp_app/core/widgets/app_dialog.dart';
import 'package:smartshrimp_app/core/widgets/app_notice.dart';
import 'package:smartshrimp_app/core/utils/vietnamese_number.dart';
import 'package:smartshrimp_app/core/utils/vietnamese_number_input_formatter.dart';
import 'package:smartshrimp_app/features/harvest/domain/entities/harvest_event.dart';
import 'package:smartshrimp_app/features/harvest/domain/harvest_policy.dart';
import 'package:smartshrimp_app/features/harvest/presentation/view_models/harvest_controller.dart';
import 'package:smartshrimp_app/features/harvest/presentation/widgets/harvest_ui.dart';
import 'package:smartshrimp_app/features/season/domain/entities/aquaculture_season.dart';

class HarvestDetailPage extends ConsumerWidget {
  const HarvestDetailPage({
    required this.seasonId,
    required this.harvestId,
    super.key,
  });
  final String seasonId;
  final String harvestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = harvestDetailProvider((
      seasonId: seasonId,
      harvestId: harvestId,
    ));
    return ref
        .watch(provider)
        .when(
          loading: () => const HarvestScaffold(
            title: 'Chi tiết thu hoạch',
            children: [Center(child: CircularProgressIndicator())],
          ),
          error: (error, _) => HarvestScaffold(
            title: 'Chi tiết thu hoạch',
            children: [
              AppErrorState(
                error: error,
                onRetry: () => ref.invalidate(provider),
              ),
            ],
          ),
          data: (event) => HarvestScaffold(
            title: 'Chi tiết thu hoạch',
            subtitle:
                '${event.season.pond.name} · ${event.season.pond.farm?.name ?? ''}',
            children: [
              _HeroCard(event: event),
              const SizedBox(height: 16),
              _ProductionAndPriceCard(event: event),
              if (event.canConfirmPrice && event.pricePerKg == null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FilledButton(
                    onPressed:
                        ref.watch(harvestMutationProvider(seasonId)).isLoading
                        ? null
                        : () => showDialog<void>(
                            context: context,
                            builder: (_) => _ConfirmHarvestPrice(event: event),
                          ),
                    child: const Text('Bổ sung giá'),
                  ),
                ),
              const SizedBox(height: 16),
              _InfoSectionCard(
                title: 'Thông tin vụ nuôi',
                items: [
                  ('Vụ nuôi', event.season.name),
                  ('Ao nuôi', event.season.pond.name),
                  ('Trang trại', event.season.pond.farm?.name ?? '—'),
                  ('Thời điểm thu', harvestDate(event.harvestedAt)),
                ],
              ),
              const SizedBox(height: 16),
              _InfoSectionCard(
                title: 'Người mua',
                items: [
                  ('Tên người mua', event.buyerName ?? 'Không ghi nhận'),
                  ('Liên hệ', event.buyerContact ?? 'Không ghi nhận'),
                ],
              ),
              const SizedBox(height: 16),
              _InfoSectionCard(
                title: 'Ghi nhận',
                items: [
                  ('Người ghi nhận', event.recorderName ?? 'Không ghi nhận'),
                  ('Tạo lúc', harvestDate(event.createdAt)),
                  if (event.varianceReason != null)
                    ('Lý do ghi nhận', event.varianceReason!),
                ],
              ),
              if (event.note != null && event.note!.trim().isNotEmpty) ...[
                const SizedBox(height: 16),
                _NoteCard(note: event.note!.trim()),
              ],
            ],
          ),
        );
  }
}

class _ConfirmHarvestPrice extends ConsumerStatefulWidget {
  const _ConfirmHarvestPrice({required this.event});
  final HarvestEvent event;

  @override
  ConsumerState<_ConfirmHarvestPrice> createState() =>
      _ConfirmHarvestPriceState();
}

class _ConfirmHarvestPriceState extends ConsumerState<_ConfirmHarvestPrice> {
  final _form = GlobalKey<FormState>();
  String _price = '';
  String? _saveError;
  bool _saving = false;

  double? get _value => parseVietnameseNumber(_price);

  String? _validate(String? text) {
    final raw = text?.trim() ?? '';
    if (raw.isEmpty) return 'Vui lòng nhập đơn giá.';
    final normalized = normalizeVietnameseNumber(raw);
    if (normalized == null ||
        !RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(normalized)) {
      return 'Nhập đơn giá với tối đa hai chữ số thập phân.';
    }
    final price = _value;
    if (price == null || !price.isFinite || price > 999999999999.99) {
      return 'Đơn giá không hợp lệ.';
    }
    return harvestPriceError(
      price,
      enabled: widget.event.speciesThresholdsEnabled,
    );
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final event = widget.event;
      await ref
          .read(harvestMutationProvider(event.seasonId).notifier)
          .confirmPrice(event.id, _value!);
      if (!mounted) return;
      AppNoticeService.success(context, 'Đã bổ sung đơn giá thu hoạch.');
      Navigator.of(context).pop();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = harvestError(
          error,
          fallback: 'Không thể bổ sung đơn giá. Vui lòng thử lại.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final validPrice = _validate(_price) == null ? _value : null;
    final warning = validPrice != null
        ? harvestPriceWarning(
            validPrice,
            shrimpTypeFromJson(event.season.shrimpType),
            enabled: event.speciesThresholdsEnabled,
          )
        : null;
    return PopScope(
      canPop: !_saving,
      child: AppConfirmDialog(
        title: 'Chốt giá thu hoạch',
        description: 'Nhập đơn giá đã thống nhất.',
        confirmLabel: _saving ? 'Đang lưu…' : 'Chốt giá',
        level: warning == null ? AppNoticeLevel.info : AppNoticeLevel.warning,
        onCancel: () {
          if (!_saving) Navigator.of(context).pop();
        },
        onConfirm: _save,
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                enabled: !_saving,
                autovalidateMode: AutovalidateMode.onUnfocus,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: const [
                  VietnameseNumberInputFormatter(rejectNonNumeric: true),
                ],
                decoration: const InputDecoration(
                  labelText: 'Đơn giá (đ/kg)',
                  errorMaxLines: 3,
                ),
                validator: _validate,
                onChanged: (value) => setState(() => _price = value),
              ),
              const SizedBox(height: 12),
              const Text(
                'Sau khi chốt, đơn giá sẽ không thể sửa.',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const Text(
                'Nếu chưa chắc chắn, bạn có thể quay lại và bổ sung sau.',
              ),
              if (validPrice == 0) ...[
                const SizedBox(height: 8),
                const Text('Doanh thu của phiếu sẽ được ghi nhận là 0 đ.'),
              ],
              if (warning != null) Text(warning),
              if (_saveError != null)
                Text(
                  _saveError!,
                  style: const TextStyle(color: AppColors.error),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.topColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? topColor;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: const Color(0xFFF0F4F8)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x120F1C2E),
          blurRadius: 16,
          offset: Offset(0, 6),
        ),
        BoxShadow(
          color: Color(0x060F1C2E),
          blurRadius: 4,
          offset: Offset(0, 1),
        ),
      ],
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (topColor != null) Container(height: 4, color: topColor),
        Padding(padding: padding, child: child),
      ],
    ),
  );
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.event});
  final HarvestEvent event;

  @override
  Widget build(BuildContext context) {
    final (weight, weightUnit) = displayHarvestWeight(event.totalWeightKg);
    final isFinal = event.harvestType == HarvestType.finalHarvest;
    final dotColor = isFinal
        ? const Color(0xFF0F9B8E)
        : const Color(0xFF0C4E8F);
    final badgeBg = isFinal ? const Color(0xFFE2F6F3) : const Color(0xFFEAF4FF);
    final badgeFg = isFinal ? const Color(0xFF0F9B8E) : const Color(0xFF0C4E8F);

    return _DetailCard(
      topColor: const Color(0xFF1D7AD6),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(100),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      harvestTypeLabel(event.harvestType),
                      style: TextStyle(
                        color: badgeFg,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                harvestDate(event.harvestedAt),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.inkMuted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sản lượng',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.inkMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    HarvestValue(
                      weight,
                      unit: weightUnit,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Doanh thu',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.inkMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    HarvestValue(
                      event.totalRevenue,
                      unit: 'đ',
                      empty: '-',
                      compactMillions: true,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F9B8E),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProductionAndPriceCard extends StatelessWidget {
  const _ProductionAndPriceCard({required this.event});
  final HarvestEvent event;

  @override
  Widget build(BuildContext context) {
    final (weight, weightUnit) = displayHarvestWeight(event.totalWeightKg);
    return _DetailCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Sản lượng và giá bán',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _GridCell(
                      label: 'KHỐI LƯỢNG',
                      value: weight,
                      unit: weightUnit,
                    ),
                    const SizedBox(height: 16),
                    _GridCell(
                      label: 'CỠ TÔM',
                      value: event.avgSizePerKg,
                      unit: 'con/kg',
                    ),
                    const SizedBox(height: 16),
                    _GridCell(
                      label: 'TỔNG DOANH THU',
                      value: event.totalRevenue,
                      unit: 'đ',
                      empty: '-',
                      compactMillions: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _GridCell(
                      label: 'SỐ LƯỢNG THU',
                      value: int.tryParse(event.quantityCount ?? ''),
                      unit: 'con',
                      estimated: true,
                    ),
                    const SizedBox(height: 16),
                    _GridCell(
                      label: 'GIÁ BÁN',
                      value: event.pricePerKg,
                      unit: 'đ/kg',
                      empty: '-',
                    ),
                    const SizedBox(height: 16),
                    _GridCell(
                      label: 'CÒN LẠI ƯỚC TÍNH',
                      value: int.tryParse(event.estimatedRemainingCount ?? ''),
                      unit: 'con',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GridCell extends StatelessWidget {
  const _GridCell({
    required this.label,
    required this.value,
    this.unit,
    this.empty = 'Không ghi nhận',
    this.compactMillions = false,
    this.estimated = false,
  });
  final String label;
  final num? value;
  final String? unit;
  final String empty;
  final bool compactMillions;
  final bool estimated;

  @override
  Widget build(BuildContext context) {
    const valueStyle = TextStyle(
      fontSize: 14.5,
      fontWeight: FontWeight.w700,
      color: AppColors.ink,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: AppColors.inkMuted,
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 4),
        if (estimated && value != null)
          Text('~${harvestNumber(value)} $unit', style: valueStyle)
        else
          HarvestValue(
            value,
            unit: unit,
            empty: empty,
            compactMillions: compactMillions,
            style: valueStyle,
          ),
      ],
    );
  }
}

class _InfoSectionCard extends StatelessWidget {
  const _InfoSectionCard({required this.title, required this.items});

  final String title;
  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) {
    return _DetailCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              const Divider(height: 24, thickness: 1, color: Color(0xFFF1F5F9)),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  items[i].$1,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.inkMuted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                Flexible(
                  child: Text(
                    items[i].$2,
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.note});
  final String note;

  @override
  Widget build(BuildContext context) {
    return _DetailCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Ghi chú',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            note,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.ink,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
