import 'package:flutter/material.dart';
import 'api.dart';
import 'main.dart';

const _catNames = {'tayseer': 'عمرة التيسير', 'cash': 'عمرة الكاش', 'hajj': 'الحج'};

String _en(String s) => s.replaceAllMapped(RegExp(r'[٠-٩]'), (m) => '٠١٢٣٤٥٦٧٨٩'.indexOf(m[0]!).toString()).replaceAll(',', '').replaceAll('،', '').trim();

// ================= تبويب "العروض" في لوحة الإدارة =================
class AdminOffers extends StatefulWidget {
  const AdminOffers({super.key});
  @override
  State<AdminOffers> createState() => _AOS();
}

class _AOS extends State<AdminOffers> {
  List offers = [];
  bool loading = true;
  String? err;
  String cat = '', q = '';
  bool get owner => Api.me?['role'] == 'owner';

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    try {
      final j = await Api.post('allOffers');
      if (mounted) setState(() { offers = (j['offers'] as List?) ?? []; loading = false; err = null; });
    } catch (e) {
      if (mounted) setState(() { loading = false; err = msg(e); });
    }
  }

  // بعد أي تعديل: نحدّث النسخة المحفوظة على الموبايل عشان صفحة العروض تتغير
  void refreshPublic() {
    Api.memo.remove('offers');
    Api.get('offers').catchError((_) => <dynamic, dynamic>{});
  }

  Future<void> edit([Map? o, bool copy = false]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => OfferEditor(offer: o, copy: copy, owner: owner)));
    if (saved == true) { await load(); refreshPublic(); }
  }

  Future<void> toggle(Map o) async {
    final hide = '${o['status']}' != 'hidden';
    try {
      await Api.post('patchOffers', {'items': [{'id': '${o['id']}', 'status': hide ? 'hidden' : 'active'}]});
      if (mounted) snack(context, hide ? 'العرض اتخفى' : 'العرض اتظهر');
      await load();
      refreshPublic();
    } catch (e) { if (mounted) snack(context, msg(e)); }
  }

  Future<void> remove(Map o) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف العرض؟'),
        content: Text('هيتحذف "${o['title']}" نهائيًا من الموقع والأبلكيشن.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD93025)), onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Api.post('deleteOffers', {'ids': ['${o['id']}']});
      if (mounted) snack(context, 'اتحذف العرض');
      await load();
      refreshPublic();
    } catch (e) { if (mounted) snack(context, msg(e)); }
  }

  Widget row(Map o) {
    final hidden = '${o['status']}' == 'hidden';
    final price = '${o['price'] ?? ''}'.trim();
    return Opacity(
      opacity: hidden ? .55 : 1,
      child: Card(
        margin: const EdgeInsets.only(bottom: 10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => edit(o),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(width: 72, height: 72, child: NetImg(offerImg(o), fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: navy))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${o['title']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, height: 1.3)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    _tag(_catNames['${o['category']}'] ?? '${o['category']}', navy, Colors.white),
                    if (hidden) _tag('مخفي', const Color(0xFFD93025), Colors.white),
                  ]),
                  if (price.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(price, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF8A6700), fontWeight: FontWeight.w700, fontSize: 13))),
                ]),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'edit') edit(o);
                  if (v == 'copy') edit(o, true);
                  if (v == 'toggle') toggle(o);
                  if (v == 'del') remove(o);
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('تعديل')),
                  const PopupMenuItem(value: 'copy', child: Text('نسخ كعرض جديد')),
                  if (owner) PopupMenuItem(value: 'toggle', child: Text(hidden ? 'إظهار' : 'إخفاء')),
                  if (owner) const PopupMenuItem(value: 'del', child: Text('حذف', style: TextStyle(color: Color(0xFFD93025)))),
                ],
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _tag(String t, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Text(t, style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w700)),
      );

  @override
  Widget build(BuildContext context) {
    final l = offers.where((o) {
      final m = o as Map;
      return (cat.isEmpty || '${m['category']}' == cat) && (q.isEmpty || '${m['title']} ${m['hotel']} ${m['airline']} ${m['price']}'.contains(q));
    }).toList();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(backgroundColor: gold, foregroundColor: navy, onPressed: () => edit(), icon: const Icon(Icons.add), label: const Text('عرض جديد', style: TextStyle(fontWeight: FontWeight.w800))),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : err != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(err!), TextButton(onPressed: () { setState(() => loading = true); load(); }, child: const Text('جرّب تاني'))]))
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 100), children: [
                    TextField(
                      decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'ابحث في العروض', border: OutlineInputBorder(borderRadius: BorderRadius.circular(30)), contentPadding: const EdgeInsets.symmetric(vertical: 10)),
                      onChanged: (v) => setState(() => q = v.trim()),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 42,
                      child: ListView(scrollDirection: Axis.horizontal, children: [
                        for (final k in ['', 'tayseer', 'cash', 'hajj'])
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 8),
                            child: ChoiceChip(label: Text(k.isEmpty ? 'الكل' : _catNames[k]!), selected: cat == k, selectedColor: gold, onSelected: (_) => setState(() => cat = k)),
                          ),
                      ]),
                    ),
                    Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text('${l.length} عرض', style: TextStyle(color: Colors.grey.shade700))),
                    if (l.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('مفيش عروض'))),
                    for (final o in l) row(o as Map),
                  ]),
                ),
    );
  }
}

// ================= شاشة إضافة / تعديل عرض =================
class OfferEditor extends StatefulWidget {
  final Map? offer;
  final bool copy, owner;
  const OfferEditor({super.key, this.offer, this.copy = false, required this.owner});
  @override
  State<OfferEditor> createState() => _OES();
}

class _OES extends State<OfferEditor> {
  late final Map o = widget.offer ?? {};
  late final title = TextEditingController(text: '${o['title'] ?? ''}${widget.copy ? ' (نسخة)' : ''}');
  late final priceFrom = TextEditingController(text: '${o['priceFrom'] ?? ''}');
  late final price = TextEditingController(text: '${o['price'] ?? ''}');
  late final details = TextEditingController(text: '${o['details'] ?? ''}');
  late final hotel = TextEditingController(text: '${o['hotel'] ?? ''}');
  late final city = TextEditingController(text: '${o['city'] ?? ''}');
  late final airline = TextEditingController(text: '${o['airline'] ?? ''}');
  late final duration = TextEditingController(text: '${o['duration'] ?? ''}');
  late final image = TextEditingController(text: '${o['image'] ?? ''}');
  late String category = _catNames.containsKey('${o['category']}') ? '${o['category']}' : 'cash';
  late String stars = ['3', '4', '5'].contains('${o['stars']}') ? '${o['stars']}' : '';
  late bool visible = '${o['status']}' != 'hidden';
  bool busy = false;

  @override
  void dispose() {
    for (final c in [title, priceFrom, price, details, hotel, city, airline, duration, image]) { c.dispose(); }
    super.dispose();
  }

  bool get imgOk => RegExp(r'^(https://|images/)').hasMatch(image.text.trim());

  Future<void> save() async {
    if (title.text.trim().isEmpty) return snack(context, 'اكتب عنوان العرض');
    if (image.text.trim().isNotEmpty && !imgOk) return snack(context, 'الصورة لازم تبدأ بـ images/ أو https://');
    setState(() => busy = true);
    final offer = <String, dynamic>{
      if (widget.offer != null && !widget.copy) 'id': '${o['id']}',
      'title': title.text.trim(),
      'category': category,
      'priceFrom': int.tryParse(_en(priceFrom.text)) ?? 0,
      'price': price.text.trim(),
      'details': details.text.trim(),
      'hotel': hotel.text.trim(),
      'stars': stars.isEmpty ? '' : int.parse(stars),
      'city': city.text.trim(),
      'airline': airline.text.trim(),
      'duration': duration.text.trim(),
      'image': image.text.trim(),
      if (widget.owner) 'status': visible ? 'active' : 'hidden',
    };
    try {
      await Api.post('saveOffer', {'offer': offer});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) { snack(context, msg(e)); setState(() => busy = false); }
    }
  }

  Widget f(TextEditingController c, String label, {String? hint, TextInputType? kb, int lines = 1, int? maxLines, bool ltr = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          keyboardType: kb,
          minLines: lines,
          maxLines: maxLines ?? lines,
          textDirection: ltr ? TextDirection.ltr : null,
          decoration: InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder(), alignLabelWithHint: true),
          onChanged: (_) { if (c == image) setState(() {}); },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final isNew = widget.offer == null || widget.copy;
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? 'عرض جديد' : 'تعديل العرض')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: navy, minimumSize: const Size.fromHeight(50)),
            onPressed: busy ? null : save,
            child: Text(busy ? '...' : 'حفظ ونشر', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
        ),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        f(title, 'عنوان العرض'),
        const Text('القسم', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: [for (final e in _catNames.entries) ButtonSegment(value: e.key, label: Text(e.value, style: const TextStyle(fontSize: 12)))],
          selected: {category},
          onSelectionChanged: (s) => setState(() => category = s.first),
        ),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: f(priceFrom, 'السعر (رقم)', hint: '40600', kb: TextInputType.number, ltr: true)),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: f(price, 'السعر اللي يظهر للعميل', hint: 'تبدأ من 40,600 ج.م')),
        ]),
        f(details, 'التفاصيل (كل سطر معلومة)', lines: 6, maxLines: 16),
        f(hotel, 'الفندق'),
        const Text('تصنيف الفندق (نجوم)', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (final s in ['', '3', '4', '5']) ChoiceChip(label: Text(s.isEmpty ? 'بدون' : '$s نجوم'), selected: stars == s, selectedColor: gold, onSelected: (_) => setState(() => stars = s)),
        ]),
        const SizedBox(height: 14),
        f(city, 'المدينة', hint: 'مكة والمدينة'),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: f(airline, 'شركة الطيران')),
          const SizedBox(width: 10),
          Expanded(child: f(duration, 'المدة', hint: '14 يوم')),
        ]),
        f(image, 'الصورة (اختياري)', hint: 'images/oct-9.jpg أو https://...', ltr: true),
        if (imgOk)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(height: 150, width: double.infinity, child: NetImg(imgUrl(image.text.trim()), fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: Colors.black12, alignment: Alignment.center, child: const Text('الصورة مش لاقيها'))))),
          ),
        if (widget.owner)
          SwitchListTile(contentPadding: EdgeInsets.zero, activeColor: gold, title: const Text('ظاهر للزوار'), subtitle: const Text('لو قفلته العرض بيتخفى من الموقع والأبلكيشن'), value: visible, onChanged: (v) => setState(() => visible = v)),
        const SizedBox(height: 20),
      ]),
    );
  }
}
