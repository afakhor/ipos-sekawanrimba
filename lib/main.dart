import 'dart:convert';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const MiniErpApp());

String rp(num v) {
  final s = v.round().abs().toString();
  final b = StringBuffer(v < 0 ? '-Rp ' : 'Rp ');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('`');
    b.write(s[i]);
  }
  return b.toString();
}
double dval(String s) => double.tryParse(s.replaceAll('`', '').replaceAll(',', '.').trim()) ?? 0;
String uid(String p) => '$p-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';

class Product { // SKU toko, Gudang Toko, Moving Average
  String sku, nama, satuan; double stok, hpp; // hpp rata-rata berjalan
  Product(this.sku, this.nama, this.satuan, {this.stok = 0, this.hpp = 0});
  Map<String, dynamic> toJson() => {'sku': sku, 'nama': nama, 'satuan': satuan, 'stok': stok, 'hpp': hpp};
  factory Product.fromJson(Map j) => Product(j['sku'], j['nama'], j['satuan'], stok: (j['stok'] as num).toDouble(), hpp: (j['hpp'] as num).toDouble());
  // Moving Average: hanya berubah saat barang MASUK
  void masuk(double qty, double biayaSatuan) {
    final nilaiLama = stok * hpp;
    stok += qty;
    hpp = stok == 0 ? 0 : (nilaiLama + qty * biayaSatuan) / stok;
  }
}
class LogKayu { // satu baris per batang, Gudang Kayu
  String id, jenis, grade, status; double panjang, dPangkal, dUjung, volFinal, hargaBeli, biayaLangsung, volTerpakai;
  LogKayu(this.id, this.jenis, this.grade, this.panjang, this.dPangkal, this.dUjung, this.volFinal, this.hargaBeli, this.biayaLangsung, {this.status = 'TERSEDIA', this.volTerpakai = 0});
  double get volEstimasi => pi / 12 * panjang * (pow(dPangkal / 100, 2) + (dPangkal / 100) * (dUjung / 100) + pow(dUjung / 100, 2));
  double get volume => volFinal > 0 ? volFinal : volEstimasi;
  double get landed => hargaBeli + biayaLangsung;
  double get costPerM3 => volume == 0 ? 0 : landed / volume;
  double get sisaVol => volume - volTerpakai;
  Map<String, dynamic> toJson() => {'id': id, 'jenis': jenis, 'grade': grade, 'status': status, 'panjang': panjang, 'dP': dPangkal, 'dU': dUjung, 'volFinal': volFinal, 'harga': hargaBeli, 'biaya': biayaLangsung, 'terpakai': volTerpakai};
  factory LogKayu.fromJson(Map j) => LogKayu(j['id'], j['jenis'], j['grade'], (j['panjang'] as num).toDouble(), (j['dP'] as num).toDouble(), (j['dU'] as num).toDouble(), (j['volFinal'] as num).toDouble(), (j['harga'] as num).toDouble(), (j['biaya'] as num).toDouble(), status: j['status'], volTerpakai: (j['terpakai'] as num).toDouble());
}
class WorkOrder {
  String id, produk, spek, status; double qtyTarget, biayaKonversi, volBahan, biayaBahan;
  WorkOrder(this.id, this.produk, this.spek, this.qtyTarget, {this.status = 'BUKA', this.biayaKonversi = 0, this.volBahan = 0, this.biayaBahan = 0});
  double get totalBiaya => biayaBahan + biayaKonversi;
  Map<String, dynamic> toJson() => {'id': id, 'produk': produk, 'spek': spek, 'status': status, 'qtyTarget': qtyTarget, 'konversi': biayaKonversi, 'volBahan': volBahan, 'biayaBahan': biayaBahan};
  factory WorkOrder.fromJson(Map j) => WorkOrder(j['id'], j['produk'], j['spek'], (j['qtyTarget'] as num).toDouble(), status: j['status'], biayaKonversi: (j['konversi'] as num).toDouble(), volBahan: (j['volBahan'] as num).toDouble(), biayaBahan: (j['biayaBahan'] as num).toDouble());
}
class OutputKayu { // hasil WO di Gudang Kayu
  String id, woId, kategori, nama, satuan; double qty, volume, nilaiAlokasi, qtyTerjual, qtyTransfer;
  OutputKayu(this.id, this.woId, this.kategori, this.nama, this.qty, this.satuan, this.volume, this.nilaiAlokasi, {this.qtyTerjual = 0, this.qtyTransfer = 0});
  double get sisaQty => qty - qtyTerjual - qtyTransfer;
  double get costSatuan => qty == 0 ? 0 : nilaiAlokasi / qty;
  Map<String, dynamic> toJson() => {'id': id, 'woId': woId, 'kategori': kategori, 'nama': nama, 'satuan': satuan, 'qty': qty, 'volume': volume, 'nilai': nilaiAlokasi, 'terjual': qtyTerjual, 'transfer': qtyTransfer};
  factory OutputKayu.fromJson(Map j) => OutputKayu(j['id'], j['woId'], j['kategori'], j['nama'], (j['qty'] as num).toDouble(), j['satuan'], (j['volume'] as num).toDouble(), (j['nilai'] as num).toDouble(), qtyTerjual: (j['terjual'] as num).toDouble(), qtyTransfer: (j['transfer'] as num).toDouble());
}
class Transaksi { // ledger umum: pembelian, penjualan, piutang, hutang, transfer, mutasi
  String id, tipe, ref, pihak, keterangan; double nilai, hpp, dibayar; DateTime tanggal;
  Transaksi(this.tipe, this.ref, this.pihak, this.nilai, {this.hpp = 0, this.dibayar = 0, this.keterangan = '', DateTime? tanggal, String? id})
      : tanggal = tanggal ?? DateTime.now(), id = id ?? uid('TRX');
  double get sisa => nilai - dibayar;
  double get laba => nilai - hpp;
  Map<String, dynamic> toJson() => {'id': id, 'tipe': tipe, 'ref': ref, 'pihak': pihak, 'ket': keterangan, 'nilai': nilai, 'hpp': hpp, 'dibayar': dibayar, 'tgl': tanggal.toIso8601String()};
  factory Transaksi.fromJson(Map j) => Transaksi(j['tipe'], j['ref'], j['pihak'], (j['nilai'] as num).toDouble(), hpp: (j['hpp'] as num).toDouble(), dibayar: (j['dibayar'] as num).toDouble(), keterangan: j['ket'] ?? '', tanggal: DateTime.parse(j['tgl']), id: j['id']);
}

class Store extends ChangeNotifier {
  List<Product> products = []; List<LogKayu> logs = []; List<WorkOrder> wos = [];
  List<OutputKayu> outputs = []; List<Transaksi> trx = [];
  double marginTransfer = 10, toleransiYield = 2;
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString('mini_erp_v1');
    if (s != null) {
      final j = jsonDecode(s);
      products = (j['products'] as List).map((e) => Product.fromJson(e)).toList();
      logs = (j['logs'] as List).map((e) => LogKayu.fromJson(e)).toList();
      wos = (j['wos'] as List).map((e) => WorkOrder.fromJson(e)).toList();
      outputs = (j['outputs'] as List).map((e) => OutputKayu.fromJson(e)).toList();
      trx = (j['trx'] as List).map((e) => Transaksi.fromJson(e)).toList();
      marginTransfer = (j['margin'] ?? 10).toDouble();
    }
    notifyListeners();
  }
  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('mini_erp_v1', jsonEncode({'products': products.map((e) => e.toJson()).toList(), 'logs': logs.map((e) => e.toJson()).toList(), 'wos': wos.map((e) => e.toJson()).toList(), 'outputs': outputs.map((e) => e.toJson()).toList(), 'trx': trx.map((e) => e.toJson()).toList(), 'margin': marginTransfer}));
    notifyListeners();
  }
  String backupJson() => jsonEncode({'products': products.map((e) => e.toJson()).toList(), 'logs': logs.map((e) => e.toJson()).toList(), 'wos': wos.map((e) => e.toJson()).toList(), 'outputs': outputs.map((e) => e.toJson()).toList(), 'trx': trx.map((e) => e.toJson()).toList()});
  double sumTipe(String t, [double Function(Transaksi)? f]) => trx.where((e) => e.tipe == t).fold<double>(0, (a, e) => a + (f?.call(e) ?? e.nilai));
  double get omsetToko => sumTipe('JUAL_TOKO');
  double get labaToko => trx.where((e) => e.tipe == 'JUAL_TOKO').fold<double>(0, (a, e) => a + e.laba);
  double get omsetKayu => sumTipe('JUAL_KAYU');
  double get labaKayu => trx.where((e) => e.tipe == 'JUAL_KAYU').fold<double>(0, (a, e) => a + e.laba);
  double get piutang => trx.where((e) => e.tipe.startsWith('JUAL')).fold<double>(0, (a, e) => a + e.sisa);
  double get hutang => trx.where((e) => e.tipe == 'BELI_TOKO').fold<double>(0, (a, e) => a + e.sisa);
  double get nilaiStokToko => products.fold<double>(0, (a, e) => a + e.stok * e.hpp);
  double get nilaiStokKayu => outputs.fold<double>(0, (a, e) => a + e.sisaQty * e.costSatuan) + logs.fold<double>(0, (a, e) => a + e.sisaVol * e.costPerM3);

  String? beliToko(Product p, String supplier, double qty, double harga, double diskon, double angkut, bool kredit) {
    if (qty <= 0 || harga < 0) return 'Qty/harga tidak valid';
    final total = qty * harga - diskon + angkut;
    p.masuk(qty, total / qty); // biaya satuan termasuk angkut masuk Moving Average
    trx.add(Transaksi('BELI_TOKO', p.sku, supplier, total, dibayar: kredit ? 0 : total, keterangan: '${p.nama} x$qty'));
    save(); return null;
  }
  String? jualToko(Product p, String customer, double qty, double harga, double diskon, bool kredit) {
    if (qty <= 0 || qty > p.stok) return 'Stok Gudang Toko tidak cukup (${p.stok})';
    final omset = qty * harga - diskon, hpp = qty * p.hpp;
    p.stok -= qty;
    trx.add(Transaksi('JUAL_TOKO', p.sku, customer, omset, hpp: hpp, dibayar: kredit ? 0 : omset, keterangan: '${p.nama} x$qty'));
    save(); return null;
  }
  String? keluarkanBahan(WorkOrder wo, LogKayu log, double vol) {
    if (wo.status != 'BUKA') return 'WO sudah tutup';
    if (vol <= 0 || vol > log.sisaVol) return 'Volume melebihi sisa log (${log.sisaVol.toStringAsFixed(3)} m3)';
    log.volTerpakai += vol;
    if (log.sisaVol <= 0.0001) log.status = 'HABIS';
    wo.volBahan += vol; wo.biayaBahan += vol * log.costPerM3; // biaya pindah ke WIP
    trx.add(Transaksi('ISSUE_BAHAN', wo.id, log.id, vol * log.costPerM3, keterangan: '$vol m3 ${log.jenis}'));
    save(); return null;
  }
  // outputs: [kategori, nama, qty, satuan, volume, nilaiJualEstimasi]
  String? tutupWo(WorkOrder wo, List<List<dynamic>> outs) {
    if (wo.status != 'BUKA') return 'WO sudah tutup';
    if (wo.volBahan <= 0) return 'Belum ada bahan dikeluarkan ke WO';
    final volOut = outs.fold<double>(0, (a, o) => a + (o[4] as double));
    final selisihPersen = (wo.volBahan - volOut).abs() / wo.volBahan * 100;
    if (selisihPersen > toleransiYield) return 'Selisih volume ${selisihPersen.toStringAsFixed(1)}% > toleransi $toleransiYield%. Cek output/sisa/waste.';
    final totalNilaiJual = outs.where((o) => o[0] != 'WASTE' && o[0] != 'REJECT').fold<double>(0, (a, o) => a + (o[5] as double));
    if (totalNilaiJual <= 0) return 'Nilai jual estimasi output harus > 0 untuk alokasi';
    for (final o in outs) {
      final kategori = o[0] as String;
      // Waste/reject tanpa nilai pulih tidak menerima alokasi, tidak masuk persediaan
      final bobot = (kategori == 'WASTE' || kategori == 'REJECT') ? 0.0 : (o[5] as double) / totalNilaiJual;
      outputs.add(OutputKayu(uid('OUT'), wo.id, kategori, o[1], o[2], o[3], o[4], wo.totalBiaya * bobot));
    }
    wo.status = 'TUTUP';
    save(); return null;
  }
  String? jualKayuLangsung(OutputKayu o, String customer, double qty, double harga, bool kredit) {
    if (qty <= 0 || qty > o.sisaQty) return 'Stok Gudang Kayu tidak cukup (${o.sisaQty})';
    o.qtyTerjual += qty;
    trx.add(Transaksi('JUAL_KAYU', o.id, customer, qty * harga, hpp: qty * o.costSatuan, dibayar: kredit ? 0 : qty * harga, keterangan: '${o.nama} x$qty'));
    save(); return null;
  }
  String? transferKeToko(OutputKayu o, String skuTujuan, double qty) {
    if (qty <= 0 || qty > o.sisaQty) return 'Stok Gudang Kayu tidak cukup (${o.sisaQty})';
    var p = products.where((e) => e.sku == skuTujuan).fold<Product?>(null,(a,e)=>a??e);
    p ??= Product(skuTujuan, o.nama, o.satuan)..also((e) => products.add(e));
    final hargaTransfer = o.costSatuan * (1 + marginTransfer / 100);
    o.qtyTransfer += qty;
    p.masuk(qty, hargaTransfer); // masuk Moving Average toko pada harga transfer
    // BUKAN omset: hanya mutasi antar gudang
    trx.add(Transaksi('TRANSFER', o.id, skuTujuan, qty * hargaTransfer, keterangan: '${o.nama} x$qty Gudang Kayu -> Gudang Toko'));
    save(); return null;
  }
  void bayar(Transaksi t, double nilai) { t.dibayar = min(t.nilai, t.dibayar + nilai); save(); }
}
extension<T> on T { T also(void Function(T) f) { f(this); return this; } }

class MiniErpApp extends StatelessWidget {
  const MiniErpApp({super.key});
  @override Widget build(BuildContext c) => MaterialApp(title: 'Mini ERP Kayu & Toko', theme: ThemeData(colorSchemeSeed: const Color(0xFF1F4E5F), useMaterial3: true), home: const Home());
}
class Home extends StatefulWidget { const Home({super.key}); @override State<Home> createState() => _HomeState(); }
class _HomeState extends State<Home> {
  final store = Store(); int tab = 0;
  @override void initState() { super.initState(); store.load(); store.addListener(() => setState(() {})); }
  @override Widget build(BuildContext c) {
    final pages = [dashboard(), toko(), kayu(), laporan()];
    return Scaffold(
      appBar: AppBar(title: const Text('Mini ERP — Toko & Olah Kayu')),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(selectedIndex: tab, onDestinationSelected: (i) => setState(() => tab = i), destinations: const [
        NavigationDestination(icon: Icon(Icons.dashboard), label: 'Dashboard'),
        NavigationDestination(icon: Icon(Icons.store), label: 'Toko'),
        NavigationDestination(icon: Icon(Icons.forest), label: 'Kayu'),
        NavigationDestination(icon: Icon(Icons.receipt_long), label: 'Laporan'),
      ]),
    );
  }
  Widget card(String t, String v, [IconData i = Icons.info]) => Card(child: ListTile(leading: Icon(i), title: Text(t), trailing: Text(v, style: const TextStyle(fontWeight: FontWeight.bold))));
  Widget dashboard() => ListView(padding: const EdgeInsets.all(12), children: [
        const Text('Dashboard Eksekutif', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        card('Omset Toko', rp(store.omsetToko), Icons.store), card('Laba Kotor Toko', rp(store.labaToko), Icons.trending_up),
        card('Omset Kayu Langsung', rp(store.omsetKayu), Icons.forest), card('Laba Kotor Kayu', rp(store.labaKayu), Icons.trending_up),
        card('Total Omset (transfer tidak dihitung)', rp(store.omsetToko + store.omsetKayu), Icons.summarize),
        card('Piutang Terbuka', rp(store.piutang), Icons.request_quote), card('Hutang Supplier', rp(store.hutang), Icons.payments),
        card('Nilai Stok Gudang Toko', rp(store.nilaiStokToko), Icons.warehouse), card('Nilai Stok Gudang Kayu', rp(store.nilaiStokKayu), Icons.warehouse),
      ]);
  Future<List<String>?> form(String title, List<String> labels) async {
    final ctrls = labels.map((_) => TextEditingController()).toList();
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(title),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [for (var i = 0; i < labels.length; i++) TextField(controller: ctrls[i], decoration: InputDecoration(labelText: labels[i]))])),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan'))]));
    return ok == true ? ctrls.map((e) => e.text).toList() : null;
  }
  void msg(String? e) { if (e != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e))); }
  Widget toko() => ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [const Expanded(child: Text('Gudang Toko — Moving Average', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
          FilledButton.icon(icon: const Icon(Icons.add), label: const Text('SKU'), onPressed: () async {
            final v = await form('Tambah SKU Toko', ['SKU', 'Nama Barang', 'Satuan']); if (v == null) return;
            store.products.add(Product(v[0], v[1], v[2])); store.save();
          })]),
        for (final p in store.products) Card(child: ListTile(
          title: Text('${p.nama} (${p.sku})'), subtitle: Text('Stok ${p.stok} ${p.satuan} • HPP rata-rata ${rp(p.hpp)}'),
          trailing: PopupMenuButton<String>(onSelected: (a) async {
            if (a == 'beli') { final v = await form('Pembelian ${p.nama}', ['Supplier', 'Qty', 'Harga Satuan', 'Diskon', 'Angkut', 'Kredit? (y/n)']); if (v != null) msg(store.beliToko(p, v[0], dval(v[1]), dval(v[2]), dval(v[3]), dval(v[4]), v[5].toLowerCase() == 'y')); }
            if (a == 'jual') { final v = await form('Penjualan ${p.nama}', ['Customer', 'Qty', 'Harga Satuan', 'Diskon', 'Kredit? (y/n)']); if (v != null) msg(store.jualToko(p, v[0], dval(v[1]), dval(v[2]), dval(v[3]), v[4].toLowerCase() == 'y')); }
          }, itemBuilder: (_) => const [PopupMenuItem(value: 'beli', child: Text('Pembelian')), PopupMenuItem(value: 'jual', child: Text('Penjualan'))]),
        )),
      ]);
  Widget kayu() => ListView(padding: const EdgeInsets.all(12), children: [
        Wrap(spacing: 8, children: [
          FilledButton.icon(icon: const Icon(Icons.add), label: const Text('Log'), onPressed: () async {
            final v = await form('Register Log', ['Jenis Kayu', 'Grade', 'Panjang (m)', 'Dia Pangkal (cm)', 'Dia Ujung (cm)', 'Volume Final m3 (0=estimasi)', 'Harga Beli', 'Angkut & Biaya Langsung']); if (v == null) return;
            store.logs.add(LogKayu(uid('LOG'), v[0], v[1], dval(v[2]), dval(v[3]), dval(v[4]), dval(v[5]), dval(v[6]), dval(v[7]))); store.save();
          }),
          FilledButton.icon(icon: const Icon(Icons.add), label: const Text('WO'), onPressed: () async {
            final v = await form('Work Order', ['Produk Target', 'Spesifikasi', 'Qty Target', 'Biaya Konversi Total']); if (v == null) return;
            store.wos.add(WorkOrder(uid('WO'), v[0], v[1], dval(v[2]), biayaKonversi: dval(v[3]))); store.save();
          }),
        ]),
        const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Log — Gudang Kayu', style: TextStyle(fontWeight: FontWeight.bold))),
        for (final l in store.logs) Card(child: ListTile(title: Text('${l.jenis} ${l.grade} (${l.id})'),
          subtitle: Text('Vol ${l.volume.toStringAsFixed(3)} m3 • sisa ${l.sisaVol.toStringAsFixed(3)} • landed ${rp(l.landed)} • ${rp(l.costPerM3)}/m3 • ${l.status}'))),
        const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Work Order', style: TextStyle(fontWeight: FontWeight.bold))),
        for (final w in store.wos) Card(child: ListTile(
          title: Text('${w.produk} (${w.id}) — ${w.status}'),
          subtitle: Text('${w.spek} • bahan ${w.volBahan.toStringAsFixed(3)} m3 / ${rp(w.biayaBahan)} • konversi ${rp(w.biayaKonversi)} • total ${rp(w.totalBiaya)}'),
          trailing: w.status == 'BUKA' ? PopupMenuButton<String>(onSelected: (a) async {
            if (a == 'bahan') {
              if (store.logs.isEmpty) return msg('Belum ada log');
              final v = await form('Keluarkan Bahan ke WO', ['LOG_ID (${store.logs.map((e) => e.id).join(', ')})', 'Volume m3']); if (v == null) return;
              final log = store.logs.where((e) => e.id == v[0].trim()).fold<LogKayu?>(null,(a,e)=>a??e);
              msg(log == null ? 'LOG_ID tidak ditemukan' : store.keluarkanBahan(w, log, dval(v[1])));
            }
            if (a == 'tutup') {
              // Format per baris output: KATEGORI|Nama|Qty|Satuan|Volume|NilaiJualEstimasi
              final v = await form('Tutup WO — Hasil Produksi', ['Output 1: KATEGORI|Nama|Qty|Satuan|Volume|NilaiJual', 'Output 2 (boleh kosong)', 'Output 3 (boleh kosong)']); if (v == null) return;
              final outs = <List<dynamic>>[];
              for (final line in v) { if (line.trim().isEmpty) continue; final x = line.split('|');
                if (x.length < 6) return msg('Format output salah: $line');
                outs.add([x[0].trim().toUpperCase(), x[1].trim(), dval(x[2]), x[3].trim(), dval(x[4]), dval(x[5])]); }
              msg(store.tutupWo(w, outs));
            }
          }, itemBuilder: (_) => const [PopupMenuItem(value: 'bahan', child: Text('Keluarkan Bahan')), PopupMenuItem(value: 'tutup', child: Text('Hasil Produksi & Tutup WO'))]) : null,
        )),
        const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Stok Output — Gudang Kayu', style: TextStyle(fontWeight: FontWeight.bold))),
        for (final o in store.outputs) Card(child: ListTile(
          title: Text('${o.nama} [${o.kategori}]'), subtitle: Text('Sisa ${o.sisaQty} ${o.satuan} • cost ${rp(o.costSatuan)}/${o.satuan} • WO ${o.woId}'),
          trailing: PopupMenuButton<String>(onSelected: (a) async {
            if (a == 'jual') { final v = await form('Jual Kayu Langsung', ['Customer', 'Qty', 'Harga Satuan', 'Kredit? (y/n)']); if (v != null) msg(store.jualKayuLangsung(o, v[0], dval(v[1]), dval(v[2]), v[3].toLowerCase() == 'y')); }
            if (a == 'transfer') { final v = await form('Transfer ke Gudang Toko (margin ${store.marginTransfer}%)', ['SKU_TB Tujuan', 'Qty']); if (v != null) msg(store.transferKeToko(o, v[0].trim(), dval(v[1]))); }
          }, itemBuilder: (_) => const [PopupMenuItem(value: 'jual', child: Text('Jual Langsung')), PopupMenuItem(value: 'transfer', child: Text('Transfer ke Toko'))]),
        )),
      ]);
  Widget laporan() => ListView(padding: const EdgeInsets.all(12), children: [
        Wrap(spacing: 8, children: [
          FilledButton.icon(icon: const Icon(Icons.copy), label: const Text('Salin Backup JSON'), onPressed: () async {
            await Clipboard.setData(ClipboardData(text: store.backupJson())); msg('Backup JSON tersalin');
          }),
          OutlinedButton.icon(icon: const Icon(Icons.percent), label: Text('Margin Transfer ${store.marginTransfer}%'), onPressed: () async {
            final v = await form('Margin Transfer (%)', ['Margin %']); if (v == null) return;
            store.marginTransfer = dval(v[0]); store.save();
          }),
        ]),
        const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Transaksi & Ledger', style: TextStyle(fontWeight: FontWeight.bold))),
        for (final t in store.trx.reversed) Card(child: ListTile(
          title: Text('${t.tipe} • ${t.keterangan}'),
          subtitle: Text('${t.tanggal.day}/${t.tanggal.month}/${t.tanggal.year} • ${t.pihak} • nilai ${rp(t.nilai)}${t.hpp > 0 ? ' • HPP ${rp(t.hpp)} • laba ${rp(t.laba)}' : ''}${t.sisa > 0 ? ' • sisa ${rp(t.sisa)}' : ''}'),
          trailing: t.sisa > 0 ? IconButton(icon: const Icon(Icons.payments), tooltip: 'Bayar', onPressed: () async {
            final v = await form('Pembayaran ${t.tipe}', ['Nilai Bayar']); if (v != null) store.bayar(t, dval(v[0]));
          }) : null,
        )),
      ]);
}
