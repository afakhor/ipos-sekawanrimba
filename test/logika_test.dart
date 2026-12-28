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
}
