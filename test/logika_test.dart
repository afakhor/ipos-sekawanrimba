import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sekawanrimba/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Smalian Bab 6.1', () {
    final log = LogKayu('LOG-1', 'Meranti', 'A', 4, 40, 30, 0, 0, 0);
    final harap = pi / 8 * 4 * (pow(0.4, 2) + pow(0.3, 2));
    expect(log.volEstimasi, closeTo(harap, 0.000001));
  });

  test('Moving average contoh Bab 5.3', () {
    final p = Product('SKU1', 'Semen', 'sak', stok: 100, hpp: 10000);
    p.masuk(50, 12000);
    expect(p.hpp, closeTo(10666.67, 0.01));
  });

  test('Jual kredit, aging, retur, pembalik', () async {
    final s = Store();
    final p = Product('SKU1', 'Semen', 'sak');
    expect(s.tambahSku(p), isNull);
    expect(s.tambahSku(Product('SKU1', 'Duplikat', 'sak')), isNotNull);
    expect(s.beliToko(p, 'Supplier', 10, 10000, 0, 0, 0, true, 30), isNull);
    expect(s.hutang, 100000);
    expect(s.jualToko(p, 'Customer', 4, 15000, 0, true, 30), isNull);
    expect(s.omsetToko, 60000);
    expect(s.labaToko, 20000);
    expect(s.piutang, 60000);
    expect(s.piutangList.single.id, startsWith('INV-'));
    expect(s.returJualToko(p, 'Customer', 1, 15000), isNull);
    expect(s.omsetToko, 45000);
    expect(p.stok, 7);
    final jual = s.trx.firstWhere((e) => e.tipe == 'JUAL_TOKO');
    expect(s.batalkan(jual, 'salah input'), isNull);
    expect(p.stok, 11);
    expect(s.audit, isNotEmpty);
  });

  test('Tutup WO alokasi NRV dan yield', () {
    final s = Store();
    final log = LogKayu('LOG-1', 'Meranti', 'A', 5, 50, 50, 5, 5000000, 0,
        angkut: 500000, bongkar: 100000, biayaLain: 100000);
    expect(s.registerLog(log, false, 0), isNull);
    expect(log.landed, 5700000);
    expect(log.costPerM3, 1140000);
    final wo = WorkOrder('WO-1', 'Papan', '2x20', 100,
        biayaKonversi: 1400000, overhead: 200000);
    s.wos.add(wo);
    expect(s.keluarkanBahan(wo, log, 5), isNull);
    expect(
        s.tutupWo(wo, [
          ['UTAMA', 'Papan', 80, 'lembar', 3.2, 8000000, 'PASS'],
          ['SISA', 'Sisa potongan', 10, 'potong', 0.5, 2000000, 'PASS'],
          ['WASTE', 'Limbah', 1, 'm3', 0.8, 0, 'PASS'],
          ['REJECT', 'Susut', 1, 'm3', 0.5, 0, 'REJECT'],
        ]),
        isNull);
    expect(wo.totalBiaya, 7300000);
    final utama = s.outputs.firstWhere((e) => e.kategori == 'UTAMA');
    expect(utama.nilaiAlokasi, closeTo(5840000, 0.01));
    expect(s.yieldUtama, closeTo(64, 0.01));
    expect(s.yieldReusable, closeTo(74, 0.01));
  });

  test('Restore backup rusak ditolak, data utuh', () {
    final s = Store();
    s.products.add(Product('SKU1', 'Semen', 'sak'));
    s.logs.add(LogKayu('LOG-1', 'Meranti', 'A', 4, 40, 30, 0, 0, 0));
    expect(s.restoreJson('bukan json'), isNotNull);
    expect(s.products.length, 1);
    // Backup aplikasi lain yang kebetulan punya products + trx
    expect(
        s.restoreJson(
            '{"app":"AplikasiLain","format":2,"products":[],"logs":[],"wos":[],"outputs":[],"trx":[]}'),
        isNotNull);
    expect(s.products.length, 1);
    expect(s.logs.length, 1);
    // Rusak di tengah: products terbaca, logs bukan data log
    expect(
        s.restoreJson(
            '{"app":"MiniErpSekawanRimba","format":2,"products":[],"logs":[123],"wos":[],"outputs":[],"trx":[]}'),
        isNotNull);
    expect(s.products.length, 1);
    expect(s.logs.length, 1);
    // Tidak lengkap: logs hilang
    expect(
        s.restoreJson(
            '{"app":"MiniErpSekawanRimba","format":2,"products":[],"wos":[],"outputs":[],"trx":[]}'),
        isNotNull);
    expect(s.products.length, 1);
    // Backup lama tanpa penanda, kelima daftar lengkap: tetap diterima
    expect(
        s.restoreJson(
            '{"products":[],"logs":[],"wos":[],"outputs":[],"trx":[]}'),
        isNull);
    expect(s.products.length, 0);
    final backup = Store()
      ..products.add(Product('SKU2', 'Pasir', 'm3'));
    expect(s.restoreJson(backup.backupJson()), isNull);
    expect(s.products.single.sku, 'SKU2');
  });
  test('Master pihak, nota multi, limit, pembayaran, impor anti-duplikat', () {
    final s = Store();
    s.tambahSku(Product('SMN', 'Semen', 'sak', hargaJual: 60000));
    s.tambahSku(Product('PSR', 'Pasir', 'm3', hargaJual: 250000));
    expect(s.tambahPihak('PT Sumber', 'Supplier', 'TB', 30, 0, ''), isNull);
    expect(s.tambahPihak('PT Sumber', 'Supplier', 'TB', 30, 0, ''), isNotNull);
    expect(s.tambahPihak('Pak Budi', 'Customer', 'TB', 14, 1000000, ''), isNull);
    // Nota beli 2 baris kredit
    expect(
        s.notaToko(true, 'PT Sumber', [
          ['SMN', 100.0, 50000.0],
          ['PSR', 10.0, 200000.0],
        ], true, 30),
        isNull);
    expect(s.products[0].stok, 100);
    expect(s.hutang, 7000000);
    // Nota jual melebihi limit kredit ditolak utuh
    expect(
        s.notaToko(false, 'Pak Budi', [
          ['SMN', 50.0, 60000.0],
        ], true, 14),
        isNotNull);
    expect(s.products[0].stok, 100);
    // Nota jual dalam limit, lalu cicil 2x tercatat riwayatnya
    expect(
        s.notaToko(false, 'Pak Budi', [
          ['SMN', 10.0, 60000.0],
        ], true, 14),
        isNull);
    final inv = s.piutangList.single;
    s.bayar(inv, 200000, 'Transfer');
    s.bayar(inv, 400000);
    expect(inv.sisa, 0);
    expect(s.pembayaran.length, 2);
    expect(s.pembayaran.first['metode'], 'Transfer');
    // Impor CSV: masuk sekali, kedua duplikat dilewati
    const csv = 'BELI;SMN;10;51000;PT Sumber\nJUAL;SMN;5;61000;Pak Budi';
    final (masuk, _, _) = s.imporCsv(csv);
    expect(masuk, 2);
    final (masuk2, dilewati2, _) = s.imporCsv(csv);
    expect(masuk2, 0);
    expect(dilewati2, 2);
    // Backup memuat pihak + pembayaran
    final s2 = Store();
    expect(s2.restoreJson(s.backupJson()), isNull);
    expect(s2.pihak.length, 2);
    expect(s2.pembayaran.length, 2);
  });
  test('BEP, anti-minus nota, margin periode', () {
    final s = Store();
    s.tambahSku(Product('SMN', 'Semen', 'sak', hargaJual: 60000));
    expect(s.beliToko(s.products[0], 'PT Sumber', 100, 50000, 0, 0, 0, true, 30),
        isNull);
    // Di bawah BEP 55.000 ditolak
    expect(s.jualToko(s.products[0], 'Budi', 10, 54000, 0, false, 0), isNotNull);
    expect(s.products[0].stok, 100);
    // Nota SKU sama dua baris melebihi stok ditolak utuh
    expect(
        s.notaToko(false, 'Budi', [
          ['SMN', 60.0, 60000.0],
          ['SMN', 60.0, 60000.0],
        ], false, 0),
        isNotNull);
    expect(s.products[0].stok, 100);
    // Jual sah: omset 600rb, HPP 500rb, margin 16,7%
    expect(s.jualToko(s.products[0], 'Budi', 10, 60000, 0, false, 0), isNull);
    final n = DateTime.now();
    final r = s.ringkasPeriode(
        DateTime(n.year, n.month, n.day),
        DateTime(n.year, n.month, n.day).add(const Duration(days: 1)));
    expect(r['omset'], 600000);
    expect(r['hpp'], 500000);
    expect(r['labaKotor'], 100000);
    expect(r['margin']!, closeTo(16.67, 0.01));
    expect(s.slowfastInfo(s.products[0]), contains('terjual 30 hari 10'));
    // Modal kerja: stok 90x50rb + piutang 0 - hutang 5jt
    expect(s.modalKerjaToko, 4500000 - 5000000);
  });
  test('ERP: jurnal seimbang, PO, level harga, tutup periode', () {
    final s = Store();
    s.tambahSku(Product('SMN', 'Semen', 'sak', hargaJual: 62500));
    s.tambahPihak('Pak Budi', 'Customer', 'TB', 14, 0, '');
    s.pihak.last['level'] = 'TB LEVEL 1';
    expect(s.hargaLevel(s.products[0], 'Pak Budi'), 60000);
    // PO dibuat, belum bergerak; posting baru stok naik + hutang
    expect(s.buatDokumen('PO', 'PT Sumber', [['SMN', 100.0, 50000.0]]), isNull);
    expect(s.products[0].stok, 0);
    expect(s.postingDokumen(s.dokumen.single, true, 30), isNull);
    expect(s.products[0].stok, 100);
    expect(s.hutang, 5000000);
    // SO harga 0 = harga level 60.000, kredit
    expect(s.buatDokumen('SO', 'Pak Budi', [['SMN', 10.0, 0.0]]), isNull);
    expect(s.postingDokumen(s.dokumen.last, true, 14), isNull);
    expect(s.piutang, 600000);
    // Jurnal selalu seimbang
    final j = s.jurnalToko();
    final debit = j.fold<double>(0, (a, e) => a + (e['debit'] as double));
    final kredit = j.fold<double>(0, (a, e) => a + (e['kredit'] as double));
    expect(debit, kredit);
    // Neraca: aset = hutang + modal/laba
    final n = s.neracaToko();
    expect(n['aset'], n['hutang']! + n['modalLaba']!);
    // Tutup periode mengunci transaksi bulan ini
    expect(s.tutupPeriodeBulanIni(), isNull);
    expect(s.snapshotTutup.length, 1);
    expect(s.jualToko(s.products[0], 'Budi', 1, 60000, 0, false, 0), isNotNull);
  });
  test('Auto search, peringatan, genealogy, tanpa SKU', () {
    final s = Store();
    s.tambahSku(Product('BRG-1', 'Semen Portland', 'sak', hargaJual: 60000));
    s.tambahSku(Product('BRG-2', 'Pasir Beton', 'm3', hargaJual: 200000));
    s.tambahSku(Product('BRG-3', 'Besi Beton 10', 'btg', hargaJual: 90000));
    expect(s.cariBarang('bet').map((e) => e.nama),
        containsAll(['Pasir Beton', 'Besi Beton 10']));
    expect(s.cariBarang('sem').first.nama, 'Semen Portland');
    expect(s.saranNama('be').length, greaterThanOrEqualTo(2));
    expect(s.barangDariNama('pasir beton')!.nama, 'Pasir Beton');
    expect(s.peringatan().any((e) => e.contains('Stok habis')), isTrue);
    expect(s.aturanValidasi().length, greaterThan(5));
    // Nota pakai nama, bukan nomor SKU
    s.beliToko(s.products[0], 'PT Sumber', 10, 50000, 0, 0, 0, false, 0);
    expect(s.notaToko(false, 'Budi', [['Semen Portland', 2.0, 60000.0]],
        false, 0), isNull);
    expect(s.products[0].stok, 8);
  });
}
