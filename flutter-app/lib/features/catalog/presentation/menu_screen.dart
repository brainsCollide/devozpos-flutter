import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devoz_pos/app/data_providers.dart';
import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/app/router.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/features/cart/application/cart_controller.dart';
import 'package:devoz_pos/features/catalog/application/catalog_providers.dart';
import 'package:devoz_pos/features/catalog/presentation/product_sheet.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/utilities/money.dart';
import 'package:devoz_pos/shared/widgets/app_button.dart';
import 'package:devoz_pos/shared/widgets/empty_state.dart';
import 'package:devoz_pos/shared/widgets/inline_notice.dart';
import 'package:devoz_pos/shared/widgets/section_card.dart';

/// Product catalog for taking orders. Reads only the local cache, so it works
/// exactly the same offline.
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key});

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(catalogCategoriesProvider).value ?? const <CachedCategory>[];
    final products = ref.watch(catalogProductsProvider);
    final filter = ref.watch(catalogFilterProvider);
    final cart = ref.watch(cartControllerProvider);
    final overview = ref.watch(catalogOverviewProvider).value;
    final online = ref.watch(networkStatusProvider).value;
    final compact = MediaQuery.sizeOf(context).width < 620;
    final horizontal = compact ? 16.0 : 28.0;

    return Column(
      children: [
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(horizontal, compact ? 14 : 24, horizontal, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Menu', style: context.text.headlineLarge),
                        const SizedBox(height: 14),
                        if (online == false) ...[
                          const InlineNotice(
                            title: 'Mode offline',
                            message:
                                'Menu dibaca dari katalog yang tersimpan di perangkat. Order tetap bisa dibuat dan dikirim saat internet tersambung.',
                            icon: Icons.wifi_off_rounded,
                          ),
                          const SizedBox(height: 12),
                        ],
                        TextField(
                          controller: _search,
                          textInputAction: TextInputAction.search,
                          onChanged: (value) => ref.read(catalogFilterProvider.notifier).setQuery(value),
                          decoration: InputDecoration(
                            hintText: 'Cari produk atau SKU',
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: filter.query.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Hapus pencarian',
                                    icon: const Icon(Icons.close_rounded),
                                    onPressed: () {
                                      _search.clear();
                                      ref.read(catalogFilterProvider.notifier).setQuery('');
                                    },
                                  ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: const Text('Semua'),
                                  selected: filter.categoryId == null,
                                  onSelected: (_) => ref.read(catalogFilterProvider.notifier).setCategory(null),
                                ),
                              ),
                              for (final category in categories)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(category.name),
                                    selected: filter.categoryId == category.id,
                                    onSelected: (_) =>
                                        ref.read(catalogFilterProvider.notifier).setCategory(category.id),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: products.when(
                      loading: () => const Center(child: CircularProgressIndicator()),
                      error: (error, stackTrace) => const Center(
                        child: EmptyState(
                          icon: Icons.error_outline_rounded,
                          title: 'Katalog tidak dapat dibaca',
                          message: 'Terjadi kesalahan saat membaca data produk di perangkat.',
                        ),
                      ),
                      data: (items) {
                        if (items.isEmpty) {
                          final noCatalog = overview?.hasCatalog != true;
                          final filtered = filter.query.isNotEmpty || filter.categoryId != null;
                          return Center(
                            child: SingleChildScrollView(
                              child: EmptyState(
                                icon: noCatalog ? Icons.cloud_download_outlined : Icons.search_off_rounded,
                                title: noCatalog
                                    ? 'Katalog belum tersedia'
                                    : filtered
                                        ? 'Produk tidak ditemukan'
                                        : 'Belum ada produk aktif',
                                message: noCatalog
                                    ? 'Sinkronkan sekali saat online agar produk tersimpan di perangkat.'
                                    : filtered
                                        ? 'Coba kata kunci atau kategori lain.'
                                        : 'Tambahkan produk di dashboard owner, lalu sinkronkan.',
                                action: noCatalog
                                    ? AppButton(
                                        label: 'Buka sinkronisasi',
                                        expand: false,
                                        variant: AppButtonVariant.secondary,
                                        onPressed: () => context.go(AppRoutes.sync),
                                      )
                                    : null,
                              ),
                            ),
                          );
                        }
                        return GridView.builder(
                          padding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 20),
                          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 210,
                            mainAxisExtent: 208,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                          ),
                          itemCount: items.length,
                          itemBuilder: (context, index) => _ProductCard(product: items[index]),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (cart.isNotEmpty)
          Container(
            padding: EdgeInsets.fromLTRB(horizontal, 10, horizontal, 12),
            decoration: const BoxDecoration(
              color: DevozPalette.surface,
              border: Border(top: BorderSide(color: DevozPalette.outlineSoft)),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${cart.itemCount} item', style: context.text.bodySmall?.copyWith(color: DevozPalette.inkSoft)),
                          Text(formatRupiah(cart.subtotal), style: context.text.titleMedium),
                        ],
                      ),
                    ),
                    AppButton(
                      label: 'Lihat keranjang',
                      icon: Icons.shopping_bag_outlined,
                      expand: false,
                      compact: true,
                      onPressed: () => context.push(AppRoutes.cart),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.product});

  final CachedProduct product;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: EdgeInsets.zero,
      onTap: () => showProductSheet(context, product.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 112, width: double.infinity, child: ProductImage(url: product.imageUrl)),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleSmall?.copyWith(color: DevozPalette.ink, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  formatRupiah(product.price),
                  style: context.text.bodyMedium?.copyWith(color: DevozPalette.primary, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Product photo with a neutral placeholder when there is no URL, or when the
/// image cannot be loaded (for example while offline).
class ProductImage extends StatelessWidget {
  const ProductImage({super.key, required this.url, this.fit = BoxFit.cover});

  final String? url;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: DevozPalette.neutralContainer,
      alignment: Alignment.center,
      child: const Icon(Icons.local_cafe_outlined, size: 34, color: DevozPalette.inkFaint),
    );
    final value = url;
    if (value == null || value.trim().isEmpty) return placeholder;
    return Image.network(
      value,
      fit: fit,
      errorBuilder: (context, error, stackTrace) => placeholder,
      loadingBuilder: (context, child, progress) => progress == null ? child : placeholder,
    );
  }
}
