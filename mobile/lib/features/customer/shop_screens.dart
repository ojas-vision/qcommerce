import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'address_screen.dart';
import 'cart_screen.dart';
import 'shop_state.dart';

/// Home tab: delivery promise, address, search, categories and popular products.
class ShopHome extends StatefulWidget {
  const ShopHome({super.key});
  @override
  State<ShopHome> createState() => _ShopHomeState();
}

class _ShopHomeState extends State<ShopHome> {
  List<Category> _categories = [];
  List<Product> _popular = [];
  String? _loadedFor;

  Future<void> _load(ShopState shop) async {
    final api = context.read<Api>();
    try {
      final results = await Future.wait([
        api.categories(),
        api.products(storeId: shop.store?.id, pageSize: 12)
      ]);
      if (!mounted) return;
      setState(() {
        _categories = results[0] as List<Category>;
        _popular = (results[1] as Paged<Product>).items;
        _loadedFor = shop.store?.id ?? '-';
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopState>();
    if (!shop.loading && _loadedFor != (shop.store?.id ?? '-')) {
      _loadedFor = shop.store?.id ?? '-';
      scheduleMicrotask(() => _load(shop));
    }

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await shop.init();
            await _load(shop);
          },
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(child: _Header(shop: shop)),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: GestureDetector(
                  onTap: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const SearchScreen())),
                  child: AbsorbPointer(
                    child: TextField(
                        decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            hintText: 'Search "milk", "atta", "chips"…',
                            isDense: true)),
                  ),
                ),
              ),
            ),
            if (shop.storeError != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Card(
                    color: const Color(0xFFFDE8E6),
                    child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                            '📍 ${shop.storeError}\nTry another address.')),
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: _SectionTitle('Shop by category')),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid.count(
                crossAxisCount: 4,
                mainAxisSpacing: 12,
                crossAxisSpacing: 10,
                childAspectRatio: .74,
                children: [
                  for (final c in _categories)
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => CategoryScreen(
                                  categories: _categories, initial: c))),
                      child: Column(children: [
                        AspectRatio(
                            aspectRatio: 1,
                            child: IconTile(
                                icon: c.icon,
                                size: 80,
                                color: hexColor(c.color))),
                        const SizedBox(height: 6),
                        Text(c.name,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                height: 1.15)),
                      ]),
                    ),
                ],
              ),
            ),
            const SliverToBoxAdapter(child: _SectionTitle('Popular near you')),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
              sliver: SliverGrid.count(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: .66,
                children: [
                  for (final p in _popular)
                    ProductCard(
                        product: p,
                        qty: shop.cart.qtyOf(p.id),
                        onQty: (q) => _setQty(shop, p, q)),
                ],
              ),
            ),
          ]),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: const CartBar(),
    );
  }

  Future<void> _setQty(ShopState shop, Product p, int q) async {
    try {
      await shop.setQty(p, q);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }
}

class _Header extends StatelessWidget {
  final ShopState shop;
  const _Header({required this.shop});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(children: [
        const NimbuLogo(size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: InkWell(
            onTap: () => showAddressPicker(context),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                shop.store != null
                    ? 'Delivery in ${shop.store!.etaMinutes} minutes'
                    : (shop.loading
                        ? 'Finding your store…'
                        : 'Choose a delivery address'),
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.3),
              ),
              Row(children: [
                Flexible(
                  child: Text(
                    shop.address == null
                        ? 'Add an address'
                        : '${shop.address!.label} · ${shop.address!.short}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Brand.ink2),
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down, size: 18),
              ]),
            ]),
          ),
        ),
        RoleSwitcher(session: context.watch<Session>()),
      ]),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
        child: Text(text,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      );
}

/// Sticky "n items · ₹x  View cart" bar, shown on shopping screens when the cart is not empty.
class CartBar extends StatelessWidget {
  const CartBar({super.key});
  @override
  Widget build(BuildContext context) {
    final cart = context.watch<ShopState>().cart;
    if (cart.itemCount == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: Brand.green,
        borderRadius: BorderRadius.circular(14),
        elevation: 4,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => const CartScreen())),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              const Icon(Icons.shopping_bag_outlined, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                    '${cart.itemCount} item${cart.itemCount == 1 ? '' : 's'} · ${rupees(cart.subtotal)}',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w800)),
              ),
              const Text('View cart',
                  style: TextStyle(
                      color: Brand.lime, fontWeight: FontWeight.w800)),
              const Icon(Icons.chevron_right, color: Brand.lime),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Category browser: category rail on the left, products on the right.
class CategoryScreen extends StatefulWidget {
  final List<Category> categories;
  final Category initial;
  const CategoryScreen(
      {super.key, required this.categories, required this.initial});
  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  late Category _selected = widget.initial;
  List<Product>? _products;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _products = null);
    final shop = context.read<ShopState>();
    try {
      final page = await context.read<Api>().products(
          categoryId: _selected.id, storeId: shop.store?.id, pageSize: 60);
      if (mounted) setState(() => _products = page.items);
    } catch (e) {
      if (mounted) {
        setState(() => _products = []);
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopState>();
    return Scaffold(
      appBar: AppBar(title: Text(_selected.name)),
      body: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 84,
          child: ListView(children: [
            for (final c in widget.categories)
              InkWell(
                onTap: () {
                  setState(() => _selected = c);
                  _load();
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                  decoration: BoxDecoration(
                    color: c.id == _selected.id
                        ? Colors.white
                        : Colors.transparent,
                    border: Border(
                        right: BorderSide(
                            color: c.id == _selected.id
                                ? Brand.green
                                : Colors.transparent,
                            width: 3)),
                  ),
                  child: Column(children: [
                    IconTile(icon: c.icon, size: 46, color: hexColor(c.color)),
                    const SizedBox(height: 4),
                    Text(c.name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: const TextStyle(
                            fontSize: 10.5, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
          ]),
        ),
        Expanded(
          child: _products == null
              ? const Center(child: CircularProgressIndicator())
              : _products!.isEmpty
                  ? const EmptyState(emoji: '🧺', title: 'Nothing here yet')
                  : GridView.count(
                      padding: const EdgeInsets.fromLTRB(8, 8, 12, 100),
                      crossAxisCount: 2,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: .56,
                      children: [
                        for (final p in _products!)
                          ProductCard(
                            product: p,
                            qty: shop.cart.qtyOf(p.id),
                            onQty: (q) => shop
                                .setQty(p, q)
                                .catchError((e) => showError(context, e)),
                          ),
                      ],
                    ),
        ),
      ]),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: const CartBar(),
    );
  }
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  Timer? _debounce;
  List<Product> _results = [];
  bool _searching = false;
  String _term = '';

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce =
        Timer(const Duration(milliseconds: 300), () => _search(v.trim()));
  }

  Future<void> _search(String term) async {
    setState(() {
      _term = term;
      _searching = term.isNotEmpty;
    });
    if (term.isEmpty) return setState(() => _results = []);
    try {
      final page = await context.read<Api>().products(
          search: term,
          storeId: context.read<ShopState>().store?.id,
          pageSize: 40);
      if (mounted && term == _term) setState(() => _results = page.items);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopState>();
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          onChanged: _onChanged,
          decoration: const InputDecoration(
              hintText: 'Search products',
              isDense: true,
              prefixIcon: Icon(Icons.search)),
        ),
      ),
      body: _searching && _results.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _results.isEmpty
              ? EmptyState(
                  emoji: '🔎',
                  title: _term.isEmpty
                      ? 'What are you looking for?'
                      : 'No results for "$_term"')
              : GridView.count(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: .66,
                  children: [
                    for (final p in _results)
                      ProductCard(
                          product: p,
                          qty: shop.cart.qtyOf(p.id),
                          onQty: (q) => shop
                              .setQty(p, q)
                              .catchError((e) => showError(context, e))),
                  ],
                ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: const CartBar(),
    );
  }
}
