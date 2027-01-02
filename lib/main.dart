import 'dart:convert';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

void main() => runApp(const MiniErpApp());

String rp(num v) {
  final s = v.round().abs().toString();
  final b = StringBuffer(v < 0 ? '-Rp ' : 'Rp ');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return b.toString();
}

double dval(String s) {
  var t = s.replaceAll('`', '').trim();
  if (t.contains(',')) t = t.replaceAll('.', '').replaceAll(',', '.');
  return double.tryParse(t) ?? 0;
}

String qtyFmt(double v) =>
    v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);
String tglFmt(DateTime d) => '${d.day}/${d.month}/${d.year}';
double _d(dynamic v, [double def = 0]) =>
    v == null ? def : (v as num).toDouble();

class Product {
  String sku, nama, satuan, kategori, supplierUtama, gudang, satuanBesar;
  double isiSatuan;
  double stok, hpp, hargaJual, minStock, safetyStock;
  int leadTime;
  bool aktif;
  Product(this.sku, this.nama, this.satuan,
      {this.stok = 0,
      this.hpp = 0,
      this.kategori = '',
      this.supplierUtama = '',
      this.hargaJual = 0,
      this.minStock = 0,
      this.safetyStock = 0,
      this.leadTime = 0,
      this.aktif = true,
      this.gudang = 'Utama',
      this.satuanBesar = '',
      this.isiSatuan = 1});
  Map<String, dynamic> toJson() => {
        'sku': sku, 'nama': nama, 'satuan': satuan, 'stok': stok, 'hpp': hpp,
        'kategori': kategori, 'supplier': supplierUtama,
        'hargaJual': hargaJual, 'minStock': minStock,
        'safetyStock': safetyStock, 'leadTime': leadTime, 'aktif': aktif,
        'gudang': gudang, 'satuanBesar': satuanBesar, 'isiSatuan': isiSatuan,
      };
  factory Product.fromJson(Map j) => Product(j['sku'], j['nama'], j['satuan'],
      stok: _d(j['stok']), hpp: _d(j['hpp']),
      kategori: j['kategori'] ?? '', supplierUtama: j['supplier'] ?? '',
      hargaJual: _d(j['hargaJual']), minStock: _d(j['minStock']),
      safetyStock: _d(j['safetyStock']),
      leadTime: (j['leadTime'] ?? 0) as int, aktif: j['aktif'] ?? true,
      gudang: j['gudang'] ?? 'Utama', satuanBesar: j['satuanBesar'] ?? '',
      isiSatuan: _d(j['isiSatuan'], 1));
  void masuk(double qty, double biayaSatuan) {
    final nilaiLama = stok * hpp;
    stok += qty;
    hpp = stok == 0 ? 0 : (nilaiLama + qty * biayaSatuan) / stok;
  }
}

class LogKayu {
  String id, jenis, grade, status, supplier, qc;
  double panjang, dPangkal, dUjung, volFinal, hargaBeli, biayaLangsung;
  double angkut, bongkar, biayaLain, volTerpakai;
  DateTime tanggalTerima;
  LogKayu(this.id, this.jenis, this.grade, this.panjang, this.dPangkal,
      this.dUjung, this.volFinal, this.hargaBeli, this.biayaLangsung,
      {this.status = 'TERSEDIA',
      this.volTerpakai = 0,
      this.supplier = '',
      this.qc = 'PASS',
      this.angkut = 0,
      this.bongkar = 0,
      this.biayaLain = 0,
      DateTime? tanggalTerima})
      : tanggalTerima = tanggalTerima ?? DateTime.now();
  // Smalian (Bab 6.1): V = ((A1 + A2) / 2) * L, A = pi * D^2 / 4
  double get volEstimasi =>
      pi / 8 * panjang * (pow(dPangkal / 100, 2) + pow(dUjung / 100, 2));
  double get volume => volFinal > 0 ? volFinal : volEstimasi;
  double get landed =>
      hargaBeli + biayaLangsung + angkut + bongkar + biayaLain;
  double get costPerM3 => volume == 0 ? 0 : landed / volume;
  double get sisaVol => volume - volTerpakai;
  Map<String, dynamic> toJson() => {
        'id': id, 'jenis': jenis, 'grade': grade, 'status': status,
        'panjang': panjang, 'dP': dPangkal, 'dU': dUjung,
        'volFinal': volFinal, 'harga': hargaBeli, 'biaya': biayaLangsung,
        'terpakai': volTerpakai, 'supplier': supplier, 'qc': qc,
        'angkut': angkut, 'bongkar': bongkar, 'biayaLain': biayaLain,
        'tglTerima': tanggalTerima.toIso8601String(),
      };
  factory LogKayu.fromJson(Map j) => LogKayu(
      j['id'], j['jenis'], j['grade'], _d(j['panjang']), _d(j['dP']),
      _d(j['dU']), _d(j['volFinal']), _d(j['harga']), _d(j['biaya']),
      status: j['status'] ?? 'TERSEDIA', volTerpakai: _d(j['terpakai']),
      supplier: j['supplier'] ?? '', qc: j['qc'] ?? 'PASS',
      angkut: _d(j['angkut']), bongkar: _d(j['bongkar']),
      biayaLain: _d(j['biayaLain']),
      tanggalTerima:
          j['tglTerima'] == null ? null : DateTime.parse(j['tglTerima']));
}

class WorkOrder {
  String id, produk, spek, status;
  double qtyTarget, biayaKonversi, overhead, volBahan, biayaBahan;
  DateTime tanggal;
  List<String> sumberLog, tahapan;
  WorkOrder(this.id, this.produk, this.spek, this.qtyTarget,
      {this.status = 'BUKA',
      this.biayaKonversi = 0,
      this.overhead = 0,
      this.volBahan = 0,
      this.biayaBahan = 0,
      DateTime? tanggal,
      List<String>? sumberLog,
      List<String>? tahapan})
      : tanggal = tanggal ?? DateTime.now(),
        sumberLog = sumberLog ?? [],
        tahapan = tahapan ?? [];
  double get totalBiaya => biayaBahan + biayaKonversi + overhead;
  Map<String, dynamic> toJson() => {
        'id': id, 'produk': produk, 'spek': spek, 'status': status,
        'qtyTarget': qtyTarget, 'konversi': biayaKonversi,
        'overhead': overhead, 'volBahan': volBahan,
        'biayaBahan': biayaBahan, 'tgl': tanggal.toIso8601String(),
        'sumberLog': sumberLog, 'tahapan': tahapan,
      };
  factory WorkOrder.fromJson(Map j) => WorkOrder(
      j['id'], j['produk'], j['spek'], _d(j['qtyTarget']),
      status: j['status'] ?? 'BUKA', biayaKonversi: _d(j['konversi']),
      overhead: _d(j['overhead']), volBahan: _d(j['volBahan']),
      biayaBahan: _d(j['biayaBahan']),
      tanggal: j['tgl'] == null ? null : DateTime.parse(j['tgl']),
      sumberLog: ((j['sumberLog'] ?? []) as List).cast<String>(),
      tahapan: ((j['tahapan'] ?? []) as List).cast<String>());
}

class OutputKayu {
  String id, woId, kategori, nama, satuan, qc, sumber;
  double qty, volume, nilaiAlokasi, qtyTerjual, qtyTransfer;
  OutputKayu(this.id, this.woId, this.kategori, this.nama, this.qty,
      this.satuan, this.volume, this.nilaiAlokasi,
      {this.qtyTerjual = 0,
      this.qtyTransfer = 0,
      this.qc = 'PASS',
      this.sumber = ''});
  double get sisaQty => qty - qtyTerjual - qtyTransfer;
  double get sisaVol => qty == 0 ? 0 : volume * sisaQty / qty;
  double get costSatuan => qty == 0 ? 0 : nilaiAlokasi / qty;
  double get costPerM3 => volume == 0 ? 0 : nilaiAlokasi / volume;
  bool get bisaDijual => qc == 'PASS' && kategori != 'WASTE' && kategori != 'REJECT';
  Map<String, dynamic> toJson() => {
        'id': id, 'woId': woId, 'kategori': kategori, 'nama': nama,
        'satuan': satuan, 'qty': qty, 'volume': volume,
        'nilai': nilaiAlokasi, 'terjual': qtyTerjual,
        'transfer': qtyTransfer, 'qc': qc, 'sumber': sumber,
      };
  factory OutputKayu.fromJson(Map j) => OutputKayu(
      j['id'], j['woId'], j['kategori'], j['nama'], _d(j['qty']),
      j['satuan'], _d(j['volume']), _d(j['nilai']),
      qtyTerjual: _d(j['terjual']), qtyTransfer: _d(j['transfer']),
      qc: j['qc'] ?? 'PASS', sumber: j['sumber'] ?? '');
}

class Transaksi {
  String id, tipe, ref, pihak, keterangan, status, unit;
  double nilai, hpp, dibayar, qty;
  DateTime tanggal;
  DateTime? jatuhTempo;
  Transaksi(this.tipe, this.ref, this.pihak, this.nilai,
      {this.hpp = 0,
      this.dibayar = 0,
      this.keterangan = '',
      this.qty = 0,
      this.status = 'POSTED',
      this.unit = '',
      DateTime? tanggal,
      this.jatuhTempo,
      String? id})
      : tanggal = tanggal ?? DateTime.now(),
        id = id ?? '';
  double get sisa => nilai - dibayar;
  double get laba => nilai - hpp;
  bool get aktif => status != 'VOID';
  String get statusBayar {
    if (sisa <= 0) return 'LUNAS';
    if (jatuhTempo != null && jatuhTempo!.isBefore(DateTime.now())) {
      return 'OVERDUE';
    }
    return dibayar > 0 ? 'SEBAGIAN' : 'TERBUKA';
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'tipe': tipe, 'ref': ref, 'pihak': pihak,
        'ket': keterangan, 'nilai': nilai, 'hpp': hpp, 'dibayar': dibayar,
        'qty': qty, 'status': status, 'unit': unit,
        'tgl': tanggal.toIso8601String(),
        'tempo': jatuhTempo?.toIso8601String(),
      };
  factory Transaksi.fromJson(Map j) => Transaksi(
      j['tipe'], j['ref'], j['pihak'], _d(j['nilai']),
      hpp: _d(j['hpp']), dibayar: _d(j['dibayar']),
      keterangan: j['ket'] ?? '', qty: _d(j['qty']),
      status: j['status'] ?? 'POSTED', unit: j['unit'] ?? '',
      tanggal: DateTime.parse(j['tgl']),
      jatuhTempo: j['tempo'] == null ? null : DateTime.parse(j['tempo']),
      id: j['id']);
}

class Store extends ChangeNotifier {
  List<Product> products = [];
  List<LogKayu> logs = [];
  List<WorkOrder> wos = [];
  List<OutputKayu> outputs = [];
  List<Transaksi> trx = [];
  List<Map<String, dynamic>> audit = [];
  Map<String, int> counters = {};
  double marginTransfer = 10, toleransiYield = 2;
  List<Map<String, dynamic>> pihak = [];
  List<Map<String, dynamic>> pembayaran = [];
  Set<String> imporIds = {};
  double fastHari = 30, slowHari = 90;
  List<Map<String, dynamic>> dokumen = [];
  List<String> kunciPeriode = [];
  List<Map<String, dynamic>> snapshotTutup = [];

  // ID standar Bab 4.3: PREFIX-YYYYMM-0001, unik, tidak ikut nomor baris
  String nextId(String prefix) {
    final now = DateTime.now();
    final kunci =
        '$prefix-${now.year}${now.month.toString().padLeft(2, '0')}';
    final semua = [
      ...products.map((e) => e.sku), ...logs.map((e) => e.id),
      ...wos.map((e) => e.id), ...outputs.map((e) => e.id),
      ...trx.map((e) => e.id),
    ];
    var n = counters[kunci] ?? 0;
    String id;
    do {
      n++;
      id = '$kunci-${n.toString().padLeft(4, '0')}';
    } while (semua.contains(id));
    counters[kunci] = n;
    return id;
  }

  void catatAudit(String aksi, String record, String alasan) {
    audit.add({
      'id': nextId('AUD'), 'waktu': DateTime.now().toIso8601String(),
      'aksi': aksi, 'record': record, 'alasan': alasan,
    });
  }

  Map<String, dynamic> dataJson() => {
        'app': 'MiniErpSekawanRimba', 'format': 2,
        'products': products.map((e) => e.toJson()).toList(),
        'logs': logs.map((e) => e.toJson()).toList(),
        'wos': wos.map((e) => e.toJson()).toList(),
        'outputs': outputs.map((e) => e.toJson()).toList(),
        'trx': trx.map((e) => e.toJson()).toList(),
        'audit': audit, 'counters': counters, 'margin': marginTransfer,
        'pihak': pihak, 'pembayaran': pembayaran,
        'imporIds': imporIds.toList(),
        'fastHari': fastHari, 'slowHari': slowHari,
        'toleransiYield': toleransiYield,
        'dokumen': dokumen, 'kunciPeriode': kunciPeriode,
        'snapshotTutup': snapshotTutup,
      };
  void muatJson(Map j) {
    // Urai semua ke daftar sementara dulu; data asli hanya diganti
    // sesudah seluruh file terbukti terbaca.
    final productsBaru =
        ((j['products'] ?? []) as List).map((e) => Product.fromJson(e)).toList();
    final logsBaru =
        ((j['logs'] ?? []) as List).map((e) => LogKayu.fromJson(e)).toList();
    final wosBaru =
        ((j['wos'] ?? []) as List).map((e) => WorkOrder.fromJson(e)).toList();
    final outputsBaru = ((j['outputs'] ?? []) as List)
        .map((e) => OutputKayu.fromJson(e))
        .toList();
    final trxBaru =
        ((j['trx'] ?? []) as List).map((e) => Transaksi.fromJson(e)).toList();
    final auditBaru =
        ((j['audit'] ?? []) as List).cast<Map<String, dynamic>>();
    final countersBaru = ((j['counters'] ?? {}) as Map)
        .map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
    final marginBaru = _d(j['margin'], 10);
    final pihakBaru =
        ((j['pihak'] ?? []) as List).cast<Map<String, dynamic>>();
    final pembayaranBaru =
        ((j['pembayaran'] ?? []) as List).cast<Map<String, dynamic>>();
    final imporBaru =
        ((j['imporIds'] ?? []) as List).map((e) => e.toString()).toSet();
    final fastBaru = _d(j['fastHari'], 30);
    final slowBaru = _d(j['slowHari'], 90);
    final toleransiBaru = _d(j['toleransiYield'], 2);
    final dokumenBaru =
        ((j['dokumen'] ?? []) as List).cast<Map<String, dynamic>>();
    final kunciBaru =
        ((j['kunciPeriode'] ?? []) as List).map((e) => e.toString()).toList();
    final snapshotBaru =
        ((j['snapshotTutup'] ?? []) as List).cast<Map<String, dynamic>>();
    products = productsBaru;
    logs = logsBaru;
    wos = wosBaru;
    outputs = outputsBaru;
    trx = trxBaru;
    audit = auditBaru;
    counters = countersBaru;
    marginTransfer = marginBaru;
    pihak = pihakBaru;
    pembayaran = pembayaranBaru;
    imporIds = imporBaru;
    fastHari = fastBaru;
    slowHari = slowBaru;
    toleransiYield = toleransiBaru;
    dokumen = dokumenBaru;
    kunciPeriode = kunciBaru;
    snapshotTutup = snapshotBaru;
  }

  // Database berversi (SQLite skema 1); data lama SharedPreferences
  // dimigrasi sekali, lalu SQLite yang jadi sumber utama.
  Future<Database> _db() => openDatabase('mini_erp.db', version: 1,
      onCreate: (db, v) =>
          db.execute('CREATE TABLE kv(k TEXT PRIMARY KEY, v TEXT)'));

  Future<void> load() async {
    try {
      final db = await _db();
      final rows =
          await db.query('kv', where: 'k = ?', whereArgs: ['data']);
      if (rows.isNotEmpty) {
        muatJson(jsonDecode(rows.first['v'] as String));
      } else {
        final p = await SharedPreferences.getInstance();
        final lama = p.getString('mini_erp_v1');
        if (lama != null) {
          muatJson(jsonDecode(lama));
          await save();
        }
      }
    } catch (_) {
      final p = await SharedPreferences.getInstance();
      final lama = p.getString('mini_erp_v1');
      if (lama != null) muatJson(jsonDecode(lama));
    }
    notifyListeners();
  }

  Future<void> save() async {
    final teks = jsonEncode(dataJson());
    try {
      final db = await _db();
      await db.insert('kv', {'k': 'data', 'v': teks},
          conflictAlgorithm: ConflictAlgorithm.replace);
    } catch (_) {
      final p = await SharedPreferences.getInstance();
      await p.setString('mini_erp_v1', teks);
    }
    notifyListeners();
  }

  String backupJson() => jsonEncode(dataJson());

  // Periksa penanda + urai penuh tanpa mengubah data. Mengembalikan
  // (pesanError, dataSiap, ringkasan). Backup lama sebelum penanda ada
  // tetap diterima asal kelima daftar intinya lengkap.
  (String?, Map?, String) siapkanRestore(String s) {
    try {
      final j = jsonDecode(s);
      if (j is! Map) {
        return ('File backup tidak dikenal, data tidak diubah', null, '');
      }
      if (j['app'] != null && j['app'] != 'MiniErpSekawanRimba') {
        return ('Backup aplikasi lain (${j['app']}), data tidak diubah', null, '');
      }
      if (j['app'] == 'MiniErpSekawanRimba' && j['format'] != 2) {
        return ('Format backup ${j['format']} tidak dikenal, data tidak diubah',
            null, '');
      }
      for (final kunci in ['products', 'logs', 'wos', 'outputs', 'trx']) {
        if (j[kunci] is! List) {
          return ('Backup tidak lengkap ($kunci hilang), data tidak diubah',
              null, '');
        }
      }
      // Bukti urai ke Store sementara; gagal di sini = data asli utuh.
      Store().muatJson(j);
      final ringkasan =
          '${(j['products'] as List).length} SKU, ${(j['logs'] as List).length} log, '
          '${(j['wos'] as List).length} WO, ${(j['outputs'] as List).length} output, '
          '${(j['trx'] as List).length} transaksi';
      return (null, j, ringkasan);
    } catch (_) {
      return ('Backup rusak/tidak terbaca, data tidak diubah', null, '');
    }
  }

  String? terapkanRestore(Map j) {
    try {
      muatJson(j);
      catatAudit('RESTORE', 'BACKUP', 'Restore dari backup JSON');
      save();
      return null;
    } catch (_) {
      return 'Backup rusak/tidak terbaca, data tidak diubah';
    }
  }

  String? restoreJson(String s) {
    final (error, data, _) = siapkanRestore(s);
    if (error != null) return error;
    return terapkanRestore(data!);
  }

  Iterable<Transaksi> get aktif => trx.where((e) => e.aktif);
  double sumTipe(String t, [double Function(Transaksi)? f]) => aktif
      .where((e) => e.tipe == t)
      .fold<double>(0, (a, e) => a + (f?.call(e) ?? e.nilai));
  double get omsetToko => sumTipe('JUAL_TOKO') - sumTipe('RETUR_JUAL_TOKO');
  double get labaToko =>
      sumTipe('JUAL_TOKO', (e) => e.laba) -
      sumTipe('RETUR_JUAL_TOKO', (e) => e.laba);
  double get omsetKayu => sumTipe('JUAL_KAYU') - sumTipe('RETUR_JUAL_KAYU');
  double get labaKayu =>
      sumTipe('JUAL_KAYU', (e) => e.laba) -
      sumTipe('RETUR_JUAL_KAYU', (e) => e.laba);
  double get biayaToko => sumTipe('BIAYA_TB');
  double get biayaKayu => sumTipe('BIAYA_WK');
  double get labaOperasiToko => labaToko - biayaToko;
  double get labaOperasiKayu => labaKayu - biayaKayu;
  double get piutang => max(
      0,
      aktif
              .where((e) => e.tipe.startsWith('JUAL'))
              .fold<double>(0, (a, e) => a + e.sisa) -
          sumTipe('RETUR_JUAL_TOKO') -
          sumTipe('RETUR_JUAL_KAYU'));
  double get hutang => max(
      0,
      aktif
              .where((e) =>
                  e.tipe == 'BELI_TOKO' || e.tipe == 'BELI_LOG')
              .fold<double>(0, (a, e) => a + e.sisa) -
          sumTipe('RETUR_BELI_TOKO'));
  double get kas =>
      aktif
          .where((e) => e.tipe.startsWith('JUAL'))
          .fold<double>(0, (a, e) => a + e.dibayar) +
      sumTipe('KAS_MASUK') -
      aktif
          .where((e) => e.tipe == 'BELI_TOKO' || e.tipe == 'BELI_LOG')
          .fold<double>(0, (a, e) => a + e.dibayar) -
      sumTipe('KAS_KELUAR') -
      biayaToko -
      biayaKayu -
      sumTipe('RETUR_JUAL_TOKO', (e) => e.dibayar) -
      sumTipe('RETUR_JUAL_KAYU', (e) => e.dibayar) +
      sumTipe('RETUR_BELI_TOKO', (e) => e.dibayar);
  double get nilaiStokToko =>
      products.fold<double>(0, (a, e) => a + e.stok * e.hpp);
  double get nilaiStokKayu =>
      outputs.fold<double>(0, (a, e) => a + e.sisaQty * e.costSatuan) +
      logs.fold<double>(0, (a, e) => a + e.sisaVol * e.costPerM3);
  double get nilaiWip => wos
      .where((e) => e.status == 'BUKA')
      .fold<double>(0, (a, e) => a + e.totalBiaya);
  double get nilaiSisa =>
      outputs
          .where((e) => e.kategori == 'SISA')
          .fold<double>(0, (a, e) => a + e.sisaQty * e.costSatuan);
  double get volInputWo =>
      wos.fold<double>(0, (a, e) => a + e.volBahan);
  double volOutputKategori(String k) => outputs
      .where((e) => e.kategori == k)
      .fold<double>(0, (a, e) => a + e.volume);
  double get yieldUtama =>
      volInputWo == 0 ? 0 : volOutputKategori('UTAMA') / volInputWo * 100;
  double get yieldReusable => volInputWo == 0
      ? 0
      : (volOutputKategori('UTAMA') + volOutputKategori('SISA')) /
          volInputWo *
          100;

  List<Transaksi> get piutangList => aktif
      .where((e) => e.tipe.startsWith('JUAL') && e.sisa > 0)
      .toList();
  List<Transaksi> get hutangList => aktif
      .where((e) =>
          (e.tipe == 'BELI_TOKO' || e.tipe == 'BELI_LOG') && e.sisa > 0)
      .toList();
  Map<String, double> aging(List<Transaksi> daftar) {
    final hasil = {
      'Belum jatuh tempo': 0.0, '1-30 hari': 0.0, '31-60 hari': 0.0,
      '61-90 hari': 0.0, '>90 hari': 0.0,
    };
    final kini = DateTime.now();
    for (final t in daftar) {
      final telat =
          t.jatuhTempo == null ? 0 : kini.difference(t.jatuhTempo!).inDays;
      final kunci = telat <= 0
          ? 'Belum jatuh tempo'
          : telat <= 30
              ? '1-30 hari'
              : telat <= 60
                  ? '31-60 hari'
                  : telat <= 90
                      ? '61-90 hari'
                      : '>90 hari';
      hasil[kunci] = hasil[kunci]! + t.sisa;
    }
    return hasil;
  }

  DateTime? terakhirJual(Product p) {
    DateTime? hasil;
    for (final t in aktif.where((e) => e.tipe == 'JUAL_TOKO' && e.ref == p.sku)) {
      if (hasil == null || t.tanggal.isAfter(hasil)) hasil = t.tanggal;
    }
    return hasil;
  }

  String statusGerak(Product p) {
    final t = terakhirJual(p);
    if (t == null) return 'Non-moving';
    final hari = DateTime.now().difference(t).inDays;
    if (hari <= fastHari) return 'Fast moving';
    if (hari <= (fastHari + slowHari) / 2) return 'Normal';
    if (hari <= slowHari) return 'Slow moving';
    return 'Non-moving';
  }

  double rop(Product p) {
    final sejak = DateTime.now().subtract(const Duration(days: 30));
    final qty30 = aktif
        .where((e) =>
            e.tipe == 'JUAL_TOKO' &&
            e.ref == p.sku &&
            e.tanggal.isAfter(sejak))
        .fold<double>(0, (a, e) => a + e.qty);
    return qty30 / 30 * p.leadTime + p.safetyStock;
  }

  bool perluReorder(Product p) =>
      p.aktif && (p.stok <= rop(p) && rop(p) > 0 || p.stok <= p.minStock && p.minStock > 0);

  Transaksi _catat(Transaksi t, String prefix) {
    t.id = nextId(prefix);
    trx.add(t);
    return t;
  }

  DateTime? _tempo(bool kredit, double hari) => kredit
      ? DateTime.now().add(Duration(days: hari <= 0 ? 30 : hari.round()))
      : null;

  String? tambahSku(Product p) {
    if (p.sku.trim().isEmpty || p.nama.trim().isEmpty) {
      return 'SKU dan nama wajib diisi';
    }
    if (products.any((e) => e.sku == p.sku)) return 'SKU sudah ada (VAL-001)';
    products.add(p);
    save();
    return null;
  }

  bool get periodeTerkunci {
    final n = DateTime.now();
    return kunciPeriode
        .contains('${n.year}-${n.month.toString().padLeft(2, '0')}');
  }

  String? beliToko(Product p, String supplier, double qty, double harga,
      double diskon, double angkut, double biayaLain, bool kredit,
      double tempoHari) {
    if (periodeTerkunci) return 'Periode bulan ini sudah ditutup';
    if (qty <= 0 || harga < 0) return 'Qty/harga tidak valid (VAL-004)';
    final total = qty * harga - diskon + angkut + biayaLain;
    if (total < 0) return 'Diskon melebihi nilai pembelian';
    p.masuk(qty, total / qty);
    if (supplier.isNotEmpty) p.supplierUtama = supplier;
    _catat(
        Transaksi('BELI_TOKO', p.sku, supplier, total,
            dibayar: kredit ? 0 : total,
            qty: qty, unit: 'TB',
            keterangan: '${p.nama} x${qtyFmt(qty)}',
            jatuhTempo: _tempo(kredit, tempoHari)),
        'PUR');
    save();
    return null;
  }

  String? jualToko(Product p, String customer, double qty, double harga,
      double diskon, bool kredit, double tempoHari) {
    if (periodeTerkunci) return 'Periode bulan ini sudah ditutup';
    if (!p.aktif) return 'SKU nonaktif';
    if (qty <= 0) return 'Qty tidak valid (VAL-004)';
    if (qty > p.stok) {
      return 'Stok Gudang Toko tidak cukup (${qtyFmt(p.stok)}) (VAL-005)';
    }
    final omset = qty * harga - diskon;
    if (omset < 0) return 'Diskon melebihi nilai penjualan';
    final bep = p.hpp * 1.10;
    if (p.hpp > 0 && omset / qty < bep) {
      return 'Harga di bawah BEP ${rp(bep)} (HPP ${rp(p.hpp)} x110%), simpan ditolak';
    }
    final hpp = qty * p.hpp;
    p.stok -= qty;
    _catat(
        Transaksi('JUAL_TOKO', p.sku, customer, omset,
            hpp: hpp,
            dibayar: kredit ? 0 : omset,
            qty: qty, unit: 'TB',
            keterangan: '${p.nama} x${qtyFmt(qty)}',
            jatuhTempo: _tempo(kredit, tempoHari)),
        'INV');
    save();
    return null;
  }

  String? returJualToko(Product p, String customer, double qty, double harga) {
    if (qty <= 0 || harga < 0) return 'Qty/harga tidak valid';
    p.masuk(qty, p.hpp);
    _catat(
        Transaksi('RETUR_JUAL_TOKO', p.sku, customer, qty * harga,
            hpp: qty * p.hpp, dibayar: qty * harga, qty: qty, unit: 'TB',
            keterangan: 'Retur ${p.nama} x${qtyFmt(qty)}'),
        'RTJ');
    save();
    return null;
  }

  String? returBeliToko(
      Product p, String supplier, double qty, double harga) {
    if (qty <= 0 || qty > p.stok) {
      return 'Stok tidak cukup untuk retur (${qtyFmt(p.stok)})';
    }
    p.stok -= qty;
    _catat(
        Transaksi('RETUR_BELI_TOKO', p.sku, supplier, qty * harga,
            dibayar: qty * harga, qty: qty, unit: 'TB',
            keterangan: 'Retur beli ${p.nama} x${qtyFmt(qty)}'),
        'RTB');
    save();
    return null;
  }

  String? penyesuaianStok(Product p, double selisih, String alasan) {
    if (selisih == 0) return 'Selisih nol';
    if (p.stok + selisih < 0) return 'Stok tidak boleh negatif';
    p.stok += selisih;
    _catat(
        Transaksi('PENYESUAIAN', p.sku, alasan, selisih * p.hpp,
            qty: selisih, unit: 'TB',
            keterangan: 'Opname ${p.nama} ${selisih > 0 ? '+' : ''}${qtyFmt(selisih)}'),
        'ADJ');
    catatAudit('PENYESUAIAN', p.sku, alasan);
    save();
    return null;
  }

  String? registerLog(LogKayu log, bool kredit, double tempoHari) {
    if (log.panjang <= 0 || log.dPangkal <= 0 || log.dUjung <= 0) {
      return 'Ukuran log tidak valid';
    }
    logs.add(log);
    _catat(
        Transaksi('BELI_LOG', log.id, log.supplier, log.landed,
            dibayar: kredit ? 0 : log.landed, qty: log.volume, unit: 'WK',
            keterangan:
                'Log ${log.jenis} ${log.grade} ${log.volume.toStringAsFixed(3)} m3',
            jatuhTempo: _tempo(kredit, tempoHari)),
        'PUR');
    save();
    return null;
  }

  String? keluarkanBahan(WorkOrder wo, LogKayu log, double vol) {
    if (wo.status != 'BUKA') return 'WO sudah tutup';
    if (log.qc != 'PASS') return 'Log QC ${log.qc}, tidak bisa dipakai (VAL-011)';
    if (vol <= 0 || vol > log.sisaVol) {
      return 'Volume melebihi sisa log (${log.sisaVol.toStringAsFixed(3)} m3) (VAL-010)';
    }
    log.volTerpakai += vol;
    if (log.sisaVol <= 0.0001) log.status = 'HABIS';
    wo.volBahan += vol;
    wo.biayaBahan += vol * log.costPerM3;
    if (!wo.sumberLog.contains(log.id)) wo.sumberLog.add(log.id);
    _catat(
        Transaksi('ISSUE_BAHAN', wo.id, log.id, vol * log.costPerM3,
            qty: vol, unit: 'WK',
            keterangan: '$vol m3 ${log.jenis} ke WO'),
        'MOV');
    save();
    return null;
  }

  String? pakaiBatchKeWo(WorkOrder wo, OutputKayu o, double vol) {
    if (wo.status != 'BUKA') return 'WO sudah tutup';
    if (!o.bisaDijual) return 'Batch QC/kategori tidak bisa dipakai';
    if (vol <= 0 || vol > o.sisaVol) {
      return 'Volume melebihi sisa batch (${o.sisaVol.toStringAsFixed(3)} m3)';
    }
    final qtyPakai = o.volume == 0 ? 0.0 : o.qty * vol / o.volume;
    final biaya = vol * o.costPerM3;
    o.qtyTransfer += qtyPakai;
    wo.volBahan += vol;
    wo.biayaBahan += biaya;
    if (!wo.sumberLog.contains(o.id)) wo.sumberLog.add(o.id);
    _catat(
        Transaksi('ISSUE_BAHAN', wo.id, o.id, biaya,
            qty: vol, unit: 'WK',
            keterangan: '$vol m3 ${o.nama} ke WO'),
        'MOV');
    save();
    return null;
  }

  String? tambahTahap(WorkOrder wo, String tahap, double biaya) {
    if (wo.status != 'BUKA') return 'WO sudah tutup';
    if (tahap.trim().isEmpty || biaya < 0) return 'Tahap/biaya tidak valid';
    wo.tahapan.add('$tahap|${biaya.round()}|${tglFmt(DateTime.now())}');
    wo.biayaKonversi += biaya;
    save();
    return null;
  }

  String normalKategori(String k) {
    final u = k.trim().toUpperCase();
    if (u == 'MAIN' || u == 'UTAMA') return 'UTAMA';
    if (u == 'BYPRODUCT' || u == 'SAMPINGAN') return 'SAMPINGAN';
    if (u == 'REMNANT' || u == 'SISA') return 'SISA';
    return u;
  }

  // outputs: [kategori, nama, qty, satuan, volume, nilaiJualEstimasi, qc]
  String? tutupWo(WorkOrder wo, List<List<dynamic>> outs) {
    if (wo.status != 'BUKA') return 'WO sudah tutup';
    if (wo.volBahan <= 0) return 'Belum ada bahan dikeluarkan ke WO (VAL-009)';
    if (outs.isEmpty) return 'Output kosong';
    final volOut = outs.fold<double>(0, (a, o) => a + (o[4] as num).toDouble());
    final selisihPersen = (wo.volBahan - volOut).abs() / wo.volBahan * 100;
    if (selisihPersen > toleransiYield) {
      return 'Selisih volume ${selisihPersen.toStringAsFixed(1)}% > toleransi $toleransiYield%. Cek output/sisa/waste (VAL-013).';
    }
    final totalNilaiJual = outs
        .where((o) =>
            normalKategori(o[0]) != 'WASTE' &&
            normalKategori(o[0]) != 'REJECT')
        .fold<double>(0, (a, o) => a + (o[5] as num).toDouble());
    if (totalNilaiJual <= 0) {
      return 'Nilai jual estimasi output harus > 0 untuk alokasi NRV';
    }
    for (final o in outs) {
      final kategori = normalKategori(o[0]);
      final bobot = (kategori == 'WASTE' || kategori == 'REJECT')
          ? 0.0
          : (o[5] as num).toDouble() / totalNilaiJual;
      outputs.add(OutputKayu(nextId('OUT'), wo.id, kategori, o[1],
          (o[2] as num).toDouble(), o[3], (o[4] as num).toDouble(),
          wo.totalBiaya * bobot,
          qc: (o.length > 6 ? o[6] : 'PASS').toString().toUpperCase(),
          sumber: wo.sumberLog.join(', ')));
    }
    wo.status = 'TUTUP';
    _catat(
        Transaksi('TUTUP_WO', wo.id, wo.produk, wo.totalBiaya,
            qty: volOut, unit: 'WK',
            keterangan:
                'WO tutup, yield utama ${yieldUtama.toStringAsFixed(1)}%'),
        'MOV');
    save();
    return null;
  }

  String? jualKayuLangsung(OutputKayu o, String customer, double qty,
      double harga, bool kredit, double tempoHari) {
    if (!o.bisaDijual) return 'Output QC ${o.qc}/kategori ${o.kategori} tidak bisa dijual';
    if (qty <= 0 || qty > o.sisaQty) {
      return 'Stok Gudang Kayu tidak cukup (${qtyFmt(o.sisaQty)}) (VAL-005)';
    }
    o.qtyTerjual += qty;
    _catat(
        Transaksi('JUAL_KAYU', o.id, customer, qty * harga,
            hpp: qty * o.costSatuan,
            dibayar: kredit ? 0 : qty * harga,
            qty: qty, unit: 'WK',
            keterangan: '${o.nama} x${qtyFmt(qty)}',
            jatuhTempo: _tempo(kredit, tempoHari)),
        'INV');
    save();
    return null;
  }

  String? transferKeToko(OutputKayu o, String skuTujuan, double qty) {
    if (!o.bisaDijual) return 'Output QC ${o.qc} tidak bisa ditransfer';
    if (qty <= 0 || qty > o.sisaQty) {
      return 'Stok Gudang Kayu tidak cukup (${qtyFmt(o.sisaQty)})';
    }
    if (skuTujuan.trim().isEmpty) return 'SKU tujuan wajib diisi';
    var p = products.where((e) => e.sku == skuTujuan).firstOrNull;
    if (p == null) {
      p = Product(skuTujuan, o.nama, o.satuan, kategori: 'Kayu');
      products.add(p);
    }
    final hargaTransfer = o.costSatuan * (1 + marginTransfer / 100);
    o.qtyTransfer += qty;
    p.masuk(qty, hargaTransfer);
    _catat(
        Transaksi('TRANSFER', o.id, skuTujuan, qty * hargaTransfer,
            qty: qty, unit: 'WK',
            keterangan:
                '${o.nama} x${qtyFmt(qty)} Gudang Kayu -> Gudang Toko'),
        'MOV');
    save();
    return null;
  }

  String? catatKas(String tipe, String pihak, double nilai, String ket) {
    if (nilai <= 0) return 'Nilai harus > 0';
    _catat(
        Transaksi(tipe, '', pihak, nilai,
            dibayar: nilai, keterangan: ket,
            unit: tipe.endsWith('_TB')
                ? 'TB'
                : tipe.endsWith('_WK')
                    ? 'WK'
                    : ''),
        'KAS');
    save();
    return null;
  }

  void bayar(Transaksi t, double nilai, [String metode = 'Tunai']) {
    final masuk = min(t.sisa, max(0.0, nilai));
    if (masuk <= 0) return;
    t.dibayar += masuk;
    pembayaran.add({
      'id': nextId('PAY'), 'trxId': t.id, 'pihak': t.pihak,
      'tanggal': DateTime.now().toIso8601String(),
      'nilai': masuk, 'metode': metode, 'unit': t.unit,
    });
    save();
  }


  String? tambahPihak(String nama, String jenis, String unit, double termin,
      double limit, String telepon) {
    if (nama.trim().isEmpty) return 'Nama pihak kosong';
    if (pihak.any((e) =>
        e['nama'].toString().toLowerCase() == nama.trim().toLowerCase() &&
        e['jenis'] == jenis)) {
      return 'Pihak sudah ada di master';
    }
    pihak.add({
      'id': nextId(jenis == 'Supplier' ? 'SUP' : 'CUS'),
      'nama': nama.trim(), 'jenis': jenis, 'unit': unit,
      'termin': termin, 'limit': limit, 'telepon': telepon, 'aktif': true,
    });
    catatAudit('MASTER_PIHAK', nama.trim(), jenis);
    save();
    return null;
  }

  // Nota multi-barang: validasi semua baris dulu, baru posting satu per satu
  // lewat mesin beli/jual yang sama. Baris: [sku, qty, harga]
  String? notaToko(bool beli, String pihakNama, List<List<dynamic>> baris,
      bool kredit, double tempoHari) {
    if (baris.isEmpty) return 'Nota kosong';
    final totalQty = <String, double>{};
    for (final b in baris) {
      totalQty[b[0] as String] =
          (totalQty[b[0] as String] ?? 0) + (b[1] as double);
    }
    for (final b in baris) {
      final p = barangDariNama(b[0].toString());
      if (p == null) return 'Barang ${b[0]} tidak ditemukan';
      if ((b[1] as double) <= 0) return 'Qty ${b[0]} tidak valid';
      if (!beli && totalQty[b[0]]! > p.stok) {
        return 'Stok ${p.nama} tidak cukup (${qtyFmt(p.stok)}), nota ditolak utuh';
      }
      if (!beli && p.hpp > 0 && (b[2] as double) > 0 && (b[2] as double) < p.hpp * 1.10) {
        return 'Harga ${p.nama} di bawah BEP ${rp(p.hpp * 1.10)}, nota ditolak utuh';
      }
    }
    // Limit kredit customer dari master pihak
    if (!beli && kredit) {
      final m = pihak.where((e) => e['nama'] == pihakNama).firstOrNull;
      final limit = _d(m?['limit']);
      if (limit > 0) {
        final total = baris.fold<double>(
            0, (a, b) => a + (b[1] as double) * (b[2] as double));
        final terbuka = piutangList
            .where((e) => e.pihak == pihakNama)
            .fold<double>(0, (a, e) => a + e.sisa);
        if (terbuka + total > limit) {
          return 'Melebihi limit kredit ${rp(limit)} (terbuka ${rp(terbuka)})';
        }
      }
    }
    for (final b in baris) {
      final p = barangDariNama(b[0].toString())!;
      if (!beli && (b[2] as double) == 0) b[2] = hargaLevel(p, pihakNama);
      final e = beli
          ? beliToko(p, pihakNama, b[1] as double, b[2] as double, 0, 0, 0,
              kredit, tempoHari)
          : jualToko(p, pihakNama, b[1] as double, b[2] as double, 0, kredit,
              tempoHari);
      if (e != null) return e;
    }
    return null;
  }

  // Impor file export iPOS (CSV titik-koma): staging + validasi + anti-duplikat.
  // Format baris: TIPE;SKU;QTY;HARGA;PIHAK   TIPE = BELI atau JUAL
  (int, int, String) imporCsv(String teks) {
    var masuk = 0, dilewati = 0;
    final galat = <String>[];
    for (final baris in teks.split('\n')) {
      final t = baris.trim();
      if (t.isEmpty || t.toUpperCase().startsWith('TIPE')) continue;
      if (imporIds.contains(t)) {
        dilewati++;
        continue;
      }
      final x = t.split(';');
      if (x.length < 5) {
        galat.add(t);
        continue;
      }
      final p = products.where((e) => e.sku == x[1].trim()).firstOrNull;
      if (p == null) {
        galat.add('SKU ${x[1]} belum ada di master');
        continue;
      }
      final qty = dval(x[2]), harga = dval(x[3]);
      final e = x[0].trim().toUpperCase() == 'BELI'
          ? beliToko(p, x[4].trim(), qty, harga, 0, 0, 0, false, 0)
          : jualToko(p, x[4].trim(), qty, harga, 0, false, 0);
      if (e != null) {
        galat.add(e);
      } else {
        imporIds.add(t);
        masuk++;
      }
    }
    save();
    return (masuk, dilewati, galat.take(3).join(' | '));
  }


  // slowfast: turnover + hari stok dari mutasi jual 30 hari
  String slowfastInfo(Product p) {
    final sejak = DateTime.now().subtract(const Duration(days: 30));
    final qty30 = aktif
        .where((e) =>
            e.tipe == 'JUAL_TOKO' && e.ref == p.sku && e.tanggal.isAfter(sejak))
        .fold<double>(0, (a, e) => a + e.qty);
    if (qty30 <= 0) return 'Tidur-Mati • terjual 30 hari 0';
    final hariStok = p.stok / (qty30 / 30);
    final label = hariStok <= 30 ? 'Fast' : (hariStok <= 90 ? 'Slow' : 'Tidur');
    return '$label • terjual 30 hari ${qtyFmt(qty30)} • stok cukup ${hariStok.round()} hari';
  }

  // Ringkasan modal/omset/HPP/laba/margin toko satu periode [awal, akhir)
  Map<String, double> ringkasPeriode(DateTime awal, DateTime akhir) {
    bool dalam(Transaksi t) =>
        !t.tanggal.isBefore(awal) && t.tanggal.isBefore(akhir);
    final jual = aktif.where((e) => e.tipe == 'JUAL_TOKO' && dalam(e));
    final retur = aktif.where((e) => e.tipe == 'RETUR_JUAL_TOKO' && dalam(e));
    final omset = jual.fold<double>(0, (a, e) => a + e.nilai) -
        retur.fold<double>(0, (a, e) => a + e.nilai);
    final hpp = jual.fold<double>(0, (a, e) => a + e.hpp) -
        retur.fold<double>(0, (a, e) => a + e.hpp);
    final beli = aktif
        .where((e) => e.tipe == 'BELI_TOKO' && dalam(e))
        .fold<double>(0, (a, e) => a + e.nilai);
    final biaya = aktif
        .where((e) => e.tipe == 'BIAYA_TB' && dalam(e))
        .fold<double>(0, (a, e) => a + e.nilai);
    final labaKotor = omset - hpp;
    return {
      'omset': omset, 'hpp': hpp, 'labaKotor': labaKotor,
      'margin': omset == 0 ? 0 : labaKotor / omset * 100,
      'beli': beli, 'biaya': biaya, 'labaOperasi': labaKotor - biaya,
    };
  }

  // Modal kerja toko sekarang: stok + piutang toko - hutang toko
  double get modalKerjaToko =>
      nilaiStokToko +
      piutangList
          .where((e) => e.unit == 'TB')
          .fold<double>(0, (a, e) => a + e.sisa) -
      hutangList
          .where((e) => e.unit == 'TB')
          .fold<double>(0, (a, e) => a + e.sisa);


  // Akuntansi: jurnal otomatis dari transaksi toko, selalu seimbang
  List<Map<String, dynamic>> jurnalToko() {
    final j = <Map<String, dynamic>>[];
    void baris(Transaksi t, String akun, double debit, double kredit) {
      if (debit == 0 && kredit == 0) return;
      j.add({'id': t.id, 'tanggal': t.tanggal, 'akun': akun,
          'debit': debit, 'kredit': kredit, 'ket': t.keterangan});
    }

    for (final t in aktif.where((e) => e.unit == 'TB')) {
      switch (t.tipe) {
        case 'BELI_TOKO':
          baris(t, 'Persediaan', t.nilai, 0);
          baris(t, 'Kas', 0, t.dibayar);
          baris(t, 'Hutang Dagang', 0, t.sisa);
        case 'JUAL_TOKO':
          baris(t, 'Kas', t.dibayar, 0);
          baris(t, 'Piutang Dagang', t.sisa, 0);
          baris(t, 'Penjualan', 0, t.nilai);
          baris(t, 'HPP', t.hpp, 0);
          baris(t, 'Persediaan', 0, t.hpp);
        case 'RETUR_JUAL_TOKO':
          baris(t, 'Penjualan', t.nilai, 0);
          baris(t, 'Kas', 0, t.dibayar);
          baris(t, 'Persediaan', t.hpp, 0);
          baris(t, 'HPP', 0, t.hpp);
        case 'RETUR_BELI_TOKO':
          baris(t, 'Kas', t.dibayar, 0);
          baris(t, 'Persediaan', 0, t.nilai);
        case 'BIAYA_TB':
          baris(t, 'Biaya Operasional', t.nilai, 0);
          baris(t, 'Kas', 0, t.nilai);
        case 'KAS_MASUK':
          baris(t, 'Kas', t.nilai, 0);
          baris(t, 'Pendapatan Lain', 0, t.nilai);
        case 'KAS_KELUAR':
          baris(t, 'Biaya Operasional', t.nilai, 0);
          baris(t, 'Kas', 0, t.nilai);
      }
    }
    // Pembayaran cicilan: kas lawan piutang/hutang
    for (final p in pembayaran.where((e) => e['unit'] == 'TB')) {
      final nilai = _d(p['nilai']);
      final t = trx.where((e) => e.id == p['trxId']).firstOrNull;
      if (t == null) continue;
      if (t.tipe == 'JUAL_TOKO') {
        j.add({'id': p['id'], 'tanggal': t.tanggal, 'akun': 'Kas',
            'debit': nilai, 'kredit': 0.0, 'ket': 'Terima piutang ${p['pihak']}'});
        j.add({'id': p['id'], 'tanggal': t.tanggal, 'akun': 'Piutang Dagang',
            'debit': 0.0, 'kredit': nilai, 'ket': 'Terima piutang ${p['pihak']}'});
      } else if (t.tipe == 'BELI_TOKO') {
        j.add({'id': p['id'], 'tanggal': t.tanggal, 'akun': 'Hutang Dagang',
            'debit': nilai, 'kredit': 0.0, 'ket': 'Bayar hutang ${p['pihak']}'});
        j.add({'id': p['id'], 'tanggal': t.tanggal, 'akun': 'Kas',
            'debit': 0.0, 'kredit': nilai, 'ket': 'Bayar hutang ${p['pihak']}'});
      }
    }
    return j;
  }

  Map<String, double> bukuBesarToko() {
    final m = <String, double>{};
    for (final b in jurnalToko()) {
      m[b['akun'] as String] = (m[b['akun'] as String] ?? 0) +
          (b['debit'] as double) - (b['kredit'] as double);
    }
    return m;
  }

  Map<String, double> neracaToko() {
    final piutangToko = piutangList
        .where((e) => e.unit == 'TB')
        .fold<double>(0, (a, e) => a + e.sisa);
    final hutangToko = hutangList
        .where((e) => e.unit == 'TB')
        .fold<double>(0, (a, e) => a + e.sisa);
    final aset = kas + piutangToko + nilaiStokToko;
    return {
      'kas': kas, 'piutang': piutangToko, 'persediaan': nilaiStokToko,
      'aset': aset, 'hutang': hutangToko, 'modalLaba': aset - hutangToko,
    };
  }

  // Level harga customer: Normal 0%, TB LEVEL 2 -2%, 1 -4%, TOP -6%
  double hargaLevel(Product p, String customer) {
    final m = pihak.where((e) => e['nama'] == customer).firstOrNull;
    final level = (m?['level'] ?? 'Normal').toString();
    final potong = switch (level) {
      'TB TOP LEVEL' => 0.06,
      'TB LEVEL 1' => 0.04,
      'TB LEVEL 2' => 0.02,
      _ => 0.0,
    };
    return p.hargaJual * (1 - potong);
  }

  String? buatDokumen(String jenis, String pihakNama,
      List<List<dynamic>> baris) {
    if (baris.isEmpty) return 'Dokumen kosong';
    dokumen.add({
      'id': nextId(jenis), 'jenis': jenis, 'pihak': pihakNama,
      'baris': baris.map((b) => '${b[0]}|${b[1]}|${b[2]}').toList(),
      'status': 'TERBUKA', 'tanggal': DateTime.now().toIso8601String(),
    });
    save();
    return null;
  }

  String? postingDokumen(Map<String, dynamic> d, bool kredit, double tempo) {
    if (d['status'] != 'TERBUKA') return 'Dokumen sudah ${d['status']}';
    final baris = (d['baris'] as List).map((e) {
      final x = e.toString().split('|');
      return <dynamic>[x[0], dval(x[1]), dval(x[2])];
    }).toList();
    final e = notaToko(d['jenis'] == 'PO', d['pihak'] as String, baris,
        kredit, tempo);
    if (e != null) return e;
    d['status'] = 'SELESAI';
    save();
    return null;
  }

  String? tutupPeriodeBulanIni() {
    final n = DateTime.now();
    final kunci = '${n.year}-${n.month.toString().padLeft(2, '0')}';
    if (kunciPeriode.contains(kunci)) return 'Periode $kunci sudah ditutup';
    final neraca = neracaToko();
    snapshotTutup.add({'periode': kunci, ...neraca});
    kunciPeriode.add(kunci);
    catatAudit('TUTUP_PERIODE', kunci, 'Snapshot neraca tersimpan');
    save();
    return null;
  }

  String? transferGudang(Product p, String gudangTujuan, double qty) {
    if (gudangTujuan.trim().toLowerCase() == p.gudang.toLowerCase()) {
      return 'Gudang tujuan sama dengan asal';
    }
    if (qty <= 0 || qty > p.stok) return 'Qty transfer tidak valid';
    final dari = p.gudang;
    p.gudang = gudangTujuan;
    _catat(
        Transaksi('TRANSFER_GUDANG', p.sku, '$dari -> $gudangTujuan',
            qty * p.hpp,
            qty: qty, unit: 'TB',
            keterangan: 'Transfer ${p.nama} $dari -> $gudangTujuan'),
        'MOV');
    save();
    return null;
  }


  // Auto index + auto search/filter/suggestion: indeks token nama barang
  Map<String, List<Product>> get indeksNama {
    final m = <String, List<Product>>{};
    for (final p in products) {
      for (final token in p.nama.toLowerCase().split(RegExp(r'[^a-z0-9]+'))) {
        if (token.isEmpty) continue;
        (m[token] ??= []).add(p);
      }
    }
    return m;
  }

  List<Product> cariBarang(String q) {
    final kata = q.trim().toLowerCase();
    if (kata.isEmpty) return products;
    final skor = <Product, int>{};
    for (final p in products) {
      final nama = p.nama.toLowerCase();
      var nilai = 0;
      if (nama.startsWith(kata)) nilai += 100;
      if (nama.split(' ').any((t) => t.startsWith(kata))) nilai += 50;
      if (nama.contains(kata)) nilai += 10;
      if (p.kategori.toLowerCase().contains(kata)) nilai += 5;
      if (nilai > 0) skor[p] = nilai;
    }
    final hasil = skor.keys.toList()
      ..sort((a, b) => skor[b]!.compareTo(skor[a]!));
    return hasil;
  }

  List<String> saranNama(String q) =>
      cariBarang(q).take(5).map((e) => e.nama).toList();

  Product? barangDariNama(String nama) {
    final cocok = products.where((e) =>
        e.nama.toLowerCase() == nama.trim().toLowerCase() ||
        e.sku.toLowerCase() == nama.trim().toLowerCase());
    if (cocok.isNotEmpty) return cocok.first;
    final hasil = cariBarang(nama);
    return hasil.isEmpty ? null : hasil.first;
  }

  // Kuantor: daftar peringatan otomatis
  List<String> peringatan() {
    final w = <String>[];
    for (final p in products.where((e) => e.aktif)) {
      if (p.stok <= 0) {
        w.add('Stok habis: ${p.nama}');
      }
      else if (p.minStock > 0 && p.stok <= p.minStock) {
        w.add('Reorder: ${p.nama} sisa ${qtyFmt(p.stok)} ${p.satuan}');
      }
    }
    final batas = DateTime.now().add(const Duration(days: 7));
    for (final t in piutangList) {
      if (t.jatuhTempo != null && t.jatuhTempo!.isBefore(batas)) {
        w.add('Tagih ${t.pihak}: ${rp(t.sisa)} jatuh tempo '
            '${t.jatuhTempo!.day}/${t.jatuhTempo!.month}');
      }
    }
    for (final t in hutangList) {
      if (t.jatuhTempo != null && t.jatuhTempo!.isBefore(batas)) {
        w.add('Bayar ${t.pihak}: ${rp(t.sisa)} jatuh tempo '
            '${t.jatuhTempo!.day}/${t.jatuhTempo!.month}');
      }
    }
    for (final o in outputs.where((e) => e.qc != 'PASS' && e.sisaQty > 0)) {
      w.add('Output ${o.id} QC ${o.qc}: tidak boleh dijual');
    }
    return w;
  }

  // Relasi transitif: output -> WO -> log asal -> supplier
  String genealogyOutput(OutputKayu o) {
    final wo = wos.where((e) => e.id == o.woId).firstOrNull;
    if (wo == null) return '${o.id} (tanpa WO)';
    final logIds = wo.sumberLog;
    final supplier = logs
        .where((e) => logIds.contains(e.id))
        .map((e) => e.supplier)
        .toSet()
        .join(', ');
    return '${o.id} <- ${wo.id} <- log ${logIds.join(', ')}'
        '${supplier.isEmpty ? '' : ' <- $supplier'}';
  }

  List<String> aturanValidasi() => const [
        'Jual sah ⇔ stok cukup ∧ harga ≥ BEP (HPP×110%) ∧ limit kredit aman',
        'Nota sah ⇔ semua baris sah ∧ total qty per barang ≤ stok',
        'Output kayu boleh jual ⇔ QC = PASS',
        'Transaksi sah ⇔ periode bulan ini belum ditutup',
        'Transfer sah ⇔ gudang tujuan ≠ gudang asal ∧ qty ≤ stok',
        'PO/SO posting ⇔ status TERBUKA',
        'Restore sah ⇔ file aplikasi ini ∧ format dikenal ∧ lengkap',
      ];

  Map<String, double> agregat(String tipe, String Function(Transaksi) kunci,
      [double Function(Transaksi)? nilai]) {
    final m = <String, double>{};
    for (final t in aktif.where((e) => e.tipe == tipe)) {
      final k = kunci(t);
      m[k] = (m[k] ?? 0) + (nilai?.call(t) ?? t.nilai);
    }
    return m;
  }

  // Bab 7.4: posting tidak diedit, koreksi lewat pembalik + audit
  String? batalkan(Transaksi t, String alasan) {
    if (!t.aktif) return 'Transaksi sudah VOID';
    if (alasan.trim().isEmpty) return 'Alasan pembatalan wajib diisi';
    switch (t.tipe) {
      case 'JUAL_TOKO':
        final p = products.where((e) => e.sku == t.ref).firstOrNull;
        if (p == null || t.qty <= 0) return 'Data lama tanpa qty, tidak bisa dibalik otomatis';
        p.masuk(t.qty, t.qty == 0 ? 0 : t.hpp / t.qty);
      case 'BELI_TOKO':
        final p = products.where((e) => e.sku == t.ref).firstOrNull;
        if (p == null || t.qty <= 0) return 'Data lama tanpa qty, tidak bisa dibalik otomatis';
        if (t.qty > p.stok) return 'Stok sudah terpakai, pembalik pembelian ditolak';
        final nilaiSisa = p.stok * p.hpp - t.nilai;
        p.stok -= t.qty;
        p.hpp = p.stok == 0 ? 0 : max(0, nilaiSisa) / p.stok;
      case 'JUAL_KAYU':
        final o = outputs.where((e) => e.id == t.ref).firstOrNull;
        if (o == null || t.qty <= 0) return 'Output tidak ditemukan';
        o.qtyTerjual = max(0, o.qtyTerjual - t.qty);
      case 'TRANSFER':
        final o = outputs.where((e) => e.id == t.ref).firstOrNull;
        final p = products.where((e) => e.sku == t.pihak).firstOrNull;
        if (o == null || p == null || t.qty > p.stok) {
          return 'Stok toko tujuan sudah terpakai, pembalik ditolak';
        }
        o.qtyTransfer = max(0, o.qtyTransfer - t.qty);
        p.stok -= t.qty;
      case 'ISSUE_BAHAN':
        final wo = wos.where((e) => e.id == t.ref).firstOrNull;
        if (wo == null || wo.status != 'BUKA') {
          return 'WO sudah tutup, bahan tidak bisa dibalik';
        }
        final log = logs.where((e) => e.id == t.pihak).firstOrNull;
        if (log != null) {
          log.volTerpakai = max(0, log.volTerpakai - t.qty);
          if (log.sisaVol > 0.0001) log.status = 'TERSEDIA';
        }
        wo.volBahan = max(0, wo.volBahan - t.qty);
        wo.biayaBahan = max(0, wo.biayaBahan - t.nilai);
      case 'KAS_MASUK':
      case 'KAS_KELUAR':
      case 'BIAYA_TB':
      case 'BIAYA_WK':
        break;
      default:
        return 'Tipe ${t.tipe} tidak bisa dibalik dari sini';
    }
    t.status = 'VOID';
    _catat(
        Transaksi('PEMBALIK', t.id, t.pihak, -t.nilai,
            hpp: -t.hpp, qty: t.qty, unit: t.unit,
            keterangan: 'Pembalik ${t.tipe} ${t.id}: $alasan'),
        'MOV');
    catatAudit('PEMBALIK', t.id, alasan);
    save();
    return null;
  }
}

class MiniErpApp extends StatelessWidget {
  const MiniErpApp({super.key});
  @override
  Widget build(BuildContext c) => MaterialApp(
      title: 'Mini ERP Kayu & Toko',
      theme: ThemeData(
          colorSchemeSeed: const Color(0xFF1F4E5F), useMaterial3: true),
      home: const Home());
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final store = Store();
  int tab = 0;
  String cariToko = '', cariKayu = '', cariLaporan = '';
  @override
  void initState() {
    super.initState();
    store.load();
    store.addListener(() => setState(() {}));
  }

  @override
  Widget build(BuildContext c) {
    final pages = [dashboard(), toko(), kayu(), laporan()];
    return Scaffold(
      appBar: AppBar(title: const Text('Mini ERP — Toko & Olah Kayu • build ${String.fromEnvironment('BUILD_NO', defaultValue: 'lokal')}')),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.dashboard), label: 'Dashboard'),
            NavigationDestination(icon: Icon(Icons.store), label: 'Toko'),
            NavigationDestination(icon: Icon(Icons.forest), label: 'Kayu'),
            NavigationDestination(
                icon: Icon(Icons.receipt_long), label: 'Laporan'),
          ]),
    );
  }

  Widget card(String t, String v, [IconData i = Icons.info]) => Card(
      child: ListTile(
          leading: Icon(i),
          title: Text(t),
          trailing:
              Text(v, style: const TextStyle(fontWeight: FontWeight.bold))));
  Widget judul(String t) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(t,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)));
  Widget cari(String hint, ValueChanged<String> on) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
          onChanged: on,
          decoration: InputDecoration(
              hintText: hint,
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder())));


  static const _panel = Color(0xFF0A2A63);
  static const _garis = Color(0xFF16407F);
  static const _biru = Color(0xFF35B6FF);
  static const _oranye = Color(0xFFFF8A5C);
  static const _hijau = Color(0xFF35E0A1);
  static const _redup = Color(0xFF9DB9E8);

  Widget panelDash(String judulPanel, Widget isi) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: _panel,
            border: Border.all(color: _garis),
            borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(judulPanel,
              style: const TextStyle(
                  color: Color(0xFFCFE2FF),
                  fontSize: 13,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          isi,
        ]),
      );

  Widget angkaDash(String label, String nilai, [Color warna = Colors.white]) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(nilai,
            style: TextStyle(
                color: warna, fontSize: 18, fontWeight: FontWeight.bold)),
        Text(label, style: const TextStyle(color: _redup, fontSize: 11)),
      ]);

  double _skor(double v) => v.clamp(0, 100).toDouble();

  Widget dashboard() {
    final invToko = store.aktif.where((e) => e.tipe == 'JUAL_TOKO').length;
    final marginToko =
        store.omsetToko == 0 ? 0.0 : store.labaToko / store.omsetToko * 100;
    final totalOmset = store.omsetToko + store.omsetKayu;
    final pToko = totalOmset == 0 ? 0.0 : store.omsetToko / totalOmset;
    // Tren 12 bulan terakhir dari transaksi asli
    final kini = DateTime.now();
    List<double> tren(String jual, String retur) => [
          for (var i = 11; i >= 0; i--)
            store.aktif
                .where((e) =>
                    (e.tipe == jual || e.tipe == retur) &&
                    e.tanggal.year ==
                        DateTime(kini.year, kini.month - i).year &&
                    e.tanggal.month ==
                        DateTime(kini.year, kini.month - i).month)
                .fold<double>(
                    0, (a, e) => a + (e.tipe == jual ? e.nilai : -e.nilai))
        ];
    // Skor kesehatan 0-100 dari data asli
    final skuAktif = store.products.where((e) => e.aktif).length;
    final skuBermasalah = store.products
        .where((e) => e.aktif && (e.stok <= 0 || store.perluReorder(e)))
        .length;
    final overdue = store.piutangList
        .where((e) =>
            e.jatuhTempo != null && e.jatuhTempo!.isBefore(kini))
        .fold<double>(0, (a, e) => a + e.sisa);
    final skor = [
      _skor(skuAktif == 0 ? 0 : 100 - skuBermasalah / skuAktif * 100),
      _skor(store.piutang == 0 ? 100 : 100 - overdue / store.piutang * 100),
      _skor(marginToko * 3),
      _skor(store.yieldUtama),
      _skor(store.hutang == 0
          ? (store.kas >= 0 ? 100 : 0)
          : 50 + store.kas / store.hutang * 50),
      _skor(skuAktif == 0
          ? 0
          : 100 -
              store.products.where(store.perluReorder).length /
                  skuAktif *
                  100),
    ];
    // Peringkat barang toko dari omset asli per SKU
    final perSku = <String, double>{};
    for (final t in store.aktif.where((e) => e.tipe == 'JUAL_TOKO')) {
      perSku[t.ref] = (perSku[t.ref] ?? 0) + t.nilai;
    }
    final peringkat = perSku.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final maksRank = peringkat.isEmpty ? 1.0 : peringkat.first.value;
    String namaSku(String sku) =>
        store.products.where((e) => e.sku == sku).firstOrNull?.nama ?? sku;

    Widget cincin(double persen, Color warna, String label) => Column(children: [
          SizedBox(
              width: 86,
              height: 86,
              child: CustomPaint(
                  painter: _CincinPainter(persen / 100, warna),
                  child: Center(
                      child: Text('${persen.toStringAsFixed(0)}%',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.bold))))),
          const SizedBox(height: 4),
          Text(label,
              style: const TextStyle(color: _redup, fontSize: 11)),
        ]);

    return Container(
      color: const Color(0xFF071F4D),
      child: ListView(padding: const EdgeInsets.all(10), children: [
        const Text('Dashboard Eksekutif',
            style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold)),

        const SizedBox(height: 8),
        panelDash(
            'Modal, Untung Rugi & Margin Toko',
            Builder(builder: (context) {
              final n = DateTime.now();
              final hari = DateTime(n.year, n.month, n.day);
              final rows = <(String, Map<String, double>, Map<String, double>)>[
                ('Hari Ini vs Kemarin',
                    store.ringkasPeriode(hari, hari.add(const Duration(days: 1))),
                    store.ringkasPeriode(hari.subtract(const Duration(days: 1)), hari)),
                ('Bulan Ini vs Bulan Lalu',
                    store.ringkasPeriode(DateTime(n.year, n.month, 1),
                        DateTime(n.year, n.month + 1, 1)),
                    store.ringkasPeriode(DateTime(n.year, n.month - 1, 1),
                        DateTime(n.year, n.month, 1))),
                ('Tahun Ini vs Tahun Lalu',
                    store.ringkasPeriode(
                        DateTime(n.year, 1, 1), DateTime(n.year + 1, 1, 1)),
                    store.ringkasPeriode(
                        DateTime(n.year - 1, 1, 1), DateTime(n.year, 1, 1))),
              ];
              String baris(String label, Map<String, double> a,
                  Map<String, double> b) {
                final d = b['labaKotor'] == 0
                    ? 0.0
                    : (a['labaKotor']! - b['labaKotor']!) /
                        b['labaKotor']!.abs() * 100;
                return '$label\nomset ${rp(a['omset']!)} • modal/HPP ${rp(a['hpp']!)} • '
                    'laba ${rp(a['labaKotor']!)} • margin ${a['margin']!.toStringAsFixed(1)}% • '
                    'laba operasi ${rp(a['labaOperasi']!)} • vs lalu ${d >= 0 ? '+' : ''}${d.toStringAsFixed(1)}%';
              }

              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Modal kerja ${rp(store.modalKerjaToko)}',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    for (final r in rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(baris(r.$1, r.$2, r.$3),
                            style: const TextStyle(
                                color: _redup, fontSize: 11, height: 1.35)),
                      ),
                    const Text(
                        'Versus antar tanggal bebas ada di tab Laporan',
                        style: TextStyle(color: _biru, fontSize: 11)),
                  ]);
            })),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: panelDash(
                  'Distribusi Omset',
                  Column(children: [
                    SizedBox(
                        width: 110,
                        height: 110,
                        child: CustomPaint(
                            painter: _DonutPainter(pToko),
                            child: Center(
                                child: Text(
                                    '${(pToko * 100).toStringAsFixed(0)}%',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold))))),
                    const SizedBox(height: 6),
                    Text('Toko ${rp(store.omsetToko)}',
                        style: const TextStyle(color: _biru, fontSize: 11)),
                    Text('Kayu ${rp(store.omsetKayu)}',
                        style: const TextStyle(color: _oranye, fontSize: 11)),
                  ]))),
          const SizedBox(width: 8),
          Expanded(
              child: panelDash(
                  'Kesehatan Unit',
                  Column(children: [
                    SizedBox(
                        width: 130,
                        height: 112,
                        child: CustomPaint(painter: _RadarPainter(skor))),
                    Text(
                        'Stok ${skor[0].round()} • Piutang ${skor[1].round()} • Margin ${skor[2].round()}\nYield ${skor[3].round()} • Kas ${skor[4].round()} • Reorder ${skor[5].round()}',
                        style:
                            const TextStyle(color: _redup, fontSize: 10)),
                  ]))),
        ]),
        const SizedBox(height: 8),
        panelDash(
            'Tren Omset 12 Bulan',
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: angkaDash('Omset Toko', rp(store.omsetToko))),
                Expanded(
                    child: angkaDash(
                        'Omset Kayu', rp(store.omsetKayu), _oranye)),
              ]),
              const SizedBox(height: 6),
              SizedBox(
                  width: double.infinity,
                  height: 90,
                  child: CustomPaint(
                      painter: _TrenPainter(tren('JUAL_TOKO', 'RETUR_JUAL_TOKO'),
                          tren('JUAL_KAYU', 'RETUR_JUAL_KAYU')))),
              const Text('● Toko   ● Kayu',
                  style: TextStyle(color: _redup, fontSize: 11)),
            ])),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
              child: panelDash('Yield Utama',
                  cincin(store.yieldUtama, _biru, 'output utama / bahan'))),
          const SizedBox(width: 8),
          Expanded(
              child: panelDash(
                  'Margin Toko', cincin(marginToko, _oranye, 'laba / omset'))),
        ]),
        const SizedBox(height: 8),
        panelDash(
            'Peringkat Barang — Omset',
            peringkat.isEmpty
                ? const Text('Belum ada penjualan toko',
                    style: TextStyle(color: _redup, fontSize: 12))
                : Column(children: [
                    for (final e in peringkat.take(5)) ...[
                      Row(children: [
                        Expanded(
                            child: Text(namaSku(e.key),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 12))),
                        Text(rp(e.value),
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold)),
                      ]),
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: LinearProgressIndicator(
                              value: maksRank == 0 ? 0 : e.value / maksRank,
                              minHeight: 10,
                              backgroundColor: const Color(0xFF123A7D),
                              color: _biru)),
                    ],
                  ])),
        const SizedBox(height: 8),
        panelDash(
            'Toko Bangunan',
            Wrap(spacing: 18, runSpacing: 10, children: [
              angkaDash('Laba Kotor Toko', rp(store.labaToko)),
              angkaDash('Transaksi Penjualan', '$invToko'),
              angkaDash('Nilai Stok Toko', rp(store.nilaiStokToko)),
              angkaDash('Barang Habis',
                  '${store.products.where((e) => e.aktif && e.stok <= 0).length}'),
              angkaDash('Perlu Reorder',
                  '${store.products.where(store.perluReorder).length}'),
            ])),
        const SizedBox(height: 8),
        panelDash(
            'Olah Kayu',
            Wrap(spacing: 18, runSpacing: 10, children: [
              angkaDash('Laba Kotor Kayu', rp(store.labaKayu)),
              angkaDash('Bahan Masuk WO',
                  '${store.volInputWo.toStringAsFixed(2)} m3'),
              angkaDash(
                  'Yield Reusable', '${store.yieldReusable.toStringAsFixed(1)}%'),
              angkaDash('WO Berjalan',
                  '${store.wos.where((e) => e.status == 'BUKA').length}'),
              angkaDash('Nilai WIP', rp(store.nilaiWip)),
              angkaDash('Sisa Reusable', rp(store.nilaiSisa)),
              angkaDash('Nilai Stok Kayu', rp(store.nilaiStokKayu)),
            ])),
        const SizedBox(height: 8),
        panelDash(
            'Konsolidasi',
            Wrap(spacing: 18, runSpacing: 10, children: [
              angkaDash('Total Omset', rp(totalOmset)),
              angkaDash('Laba Operasi',
                  rp(store.labaOperasiToko + store.labaOperasiKayu)),
              angkaDash('Piutang Terbuka', rp(store.piutang)),
              angkaDash('Hutang Supplier', rp(store.hutang)),
              angkaDash('Saldo Kas', rp(store.kas), _hijau),
            ])),
      ]),
    );
  }



  Future<List<String>?> form(String title, List<String> labels,
      [List<String>? awal]) async {
    final ctrls = [
      for (var i = 0; i < labels.length; i++)
        TextEditingController(text: awal != null && i < awal.length ? awal[i] : '')
    ];
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < labels.length; i++)
                TextField(
                    controller: ctrls[i],
                    decoration: InputDecoration(labelText: labels[i]))
            ])),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Batal')),
              FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Simpan'))
            ]));
    return ok == true ? ctrls.map((e) => e.text).toList() : null;
  }

  void msg(String? e) {
    if (e != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e)));
    }
  }

  bool kredit(String s) => s.trim().toLowerCase() == 'y';


  Widget kotak(IconData ikon, String label, VoidCallback aksi) => InkWell(
        onTap: aksi,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
              color: const Color(0xFFE8F1F8),
              border: Border.all(color: const Color(0xFFB9CFE4)),
              borderRadius: BorderRadius.circular(12)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(ikon, size: 26, color: const Color(0xFF0B5C7A)),
            const SizedBox(height: 4),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w600))),
          ]),
        ),
      );

  Widget gridKotak(List<Widget> isi) => GridView.count(
        crossAxisCount: 4,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.92,
        children: isi,
      );

  Future<T?> pilih<T>(
      String judulPilih, List<T> daftar, String Function(T) label) async {
    if (daftar.isEmpty) {
      msg('Belum ada data, buat dulu');
      return null;
    }
    return showDialog<T>(
        context: context,
        builder: (c) => AlertDialog(
            title: Text(judulPilih),
            content: SizedBox(
                width: double.maxFinite,
                child: ListView(shrinkWrap: true, children: [
                  for (final e in daftar)
                    ListTile(
                        title: Text(label(e)),
                        onTap: () => Navigator.pop(c, e))
                ]))));
  }

  Future<void> formBeli(Product p) async {
    final v = await form('Pembelian ${p.nama}', [
      'Supplier', 'Qty', 'Harga Satuan', 'Diskon', 'Angkut', 'Biaya Lain',
      'Kredit? (y/n)', 'Tempo (hari)'
    ]);
    if (v != null) {
      msg(store.beliToko(p, v[0], dval(v[1]), dval(v[2]), dval(v[3]),
          dval(v[4]), dval(v[5]), kredit(v[6]), dval(v[7])));
    }
  }

  Future<void> formJual(Product p) async {
    final v = await form('Penjualan ${p.nama}', [
      'Customer', 'Qty', 'Harga Satuan', 'Diskon', 'Kredit? (y/n)',
      'Tempo (hari)'
    ], ['', '', '${p.hargaJual.round()}', '0', 'n', '30']);
    if (v != null) {
      msg(store.jualToko(p, v[0], dval(v[1]), dval(v[2]), dval(v[3]),
          kredit(v[4]), dval(v[5])));
    }
  }

  Future<void> pintuSku(String aksi) async {
    final p = await pilihBarangAutocomplete('Pilih Barang');
    if (p == null) return;
    if (aksi == 'beli') await formBeli(p);
    if (aksi == 'jual') await formJual(p);
    if (aksi == 'retur') {
      final jenis = await pilih<String>(
          'Retur ${p.nama}', ['Retur Penjualan', 'Retur Pembelian'], (e) => e);
      if (jenis == null) return;
      final v = await form('$jenis ${p.nama}',
          [jenis.contains('Penjualan') ? 'Customer' : 'Supplier', 'Qty', 'Harga Satuan']);
      if (v != null) {
        msg(jenis.contains('Penjualan')
            ? store.returJualToko(p, v[0], dval(v[1]), dval(v[2]))
            : store.returBeliToko(p, v[0], dval(v[1]), dval(v[2])));
      }
    }
    if (aksi == 'opname' || aksi == 'awal') {
      final v = await form(
          aksi == 'awal' ? 'Stok Awal ${p.nama}' : 'Opname ${p.nama}', [
        'Selisih (+/-)', 'Alasan',
        'Jika minus: Jenis (Retur Supplier/Rusak/Alasan Lain)',
        'Harga Retur (boleh 0)', 'Pihak'
      ], ['', aksi == 'awal' ? 'Stok awal' : '', 'Rusak', '0', '']);
      if (v != null) {
        final selisih = dval(v[0]);
        if (selisih < 0 && v[2].contains('Supplier') && dval(v[3]) > 0) {
          msg(store.returBeliToko(p, v[4], -selisih, dval(v[3])));
        } else {
          msg(store.penyesuaianStok(
              p, selisih, selisih < 0 ? '${v[2]}: ${v[1]}' : v[1]));
        }
      }
    }
    if (aksi == 'kartu' && mounted) {
      final gerak = store.trx.where((t) => t.ref == p.sku).toList().reversed;
      await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
              title: Text('Kartu Stok ${p.nama}'),
              content: SizedBox(
                  width: double.maxFinite,
                  child: ListView(shrinkWrap: true, children: [
                    Text('Stok sekarang ${qtyFmt(p.stok)} ${p.satuan}'),
                    for (final t in gerak)
                      ListTile(
                          dense: true,
                          title: Text('${t.tipe} ${qtyFmt(t.qty)}'),
                          subtitle: Text(
                              '${tglFmt(t.tanggal)} • ${t.pihak} • ${rp(t.nilai)}')),
                  ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Tutup'))
              ]));
    }
  }

  Future<void> daftarBayar(String judulBayar, List<Transaksi> daftar) async {
    final t = await pilih<Transaksi>(judulBayar, daftar,
        (e) => '${e.pihak} • sisa ${rp(e.sisa)}\n${e.keterangan}');
    if (t == null) return;
    final v = await form('Pembayaran ${t.pihak}', [
      'Nilai Bayar / Cicilan (sisa ${rp(t.sisa)})', 'Metode (Tunai/Transfer)'
    ], ['', 'Tunai']);
    if (v != null) {
      store.bayar(t, dval(v[0]), v[1].trim().isEmpty ? 'Tunai' : v[1].trim());
      msg('Pembayaran tercatat, sisa ${rp(t.sisa)}');
    }
  }

  Future<void> daftarMutasi(String unit) async {
    const jenisStok = {
      'BELI_TOKO', 'JUAL_TOKO', 'RETUR_JUAL_TOKO', 'RETUR_BELI_TOKO',
      'PENYESUAIAN', 'BELI_LOG', 'ISSUE_BAHAN', 'PAKAI_BATCH', 'HASIL_WO',
      'JUAL_KAYU', 'TRANSFER_TOKO'
    };
    final gerak = store.trx
        .where((t) => t.unit == unit && jenisStok.contains(t.tipe))
        .toList()
        .reversed;
    await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
            title: Text(unit == 'TB' ? 'Mutasi Stok Toko' : 'Mutasi Stok Kayu'),
            content: SizedBox(
                width: double.maxFinite,
                child: gerak.isEmpty
                    ? const Text('Belum ada mutasi')
                    : ListView(shrinkWrap: true, children: [
                        for (final t in gerak)
                          ListTile(
                              dense: true,
                              title: Text('${t.tipe} • ${t.keterangan}'),
                              subtitle: Text(
                                  '${tglFmt(t.tanggal)} • qty ${qtyFmt(t.qty)} • ${t.pihak} • ${rp(t.nilai)}')),
                      ])),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Tutup'))
            ]));
  }

  Future<void> daftarPihak(String judulPihak, List<Transaksi> sumber) async {
    final saldo = <String, double>{};
    for (final t in sumber) {
      if (t.pihak.isNotEmpty) saldo[t.pihak] = (saldo[t.pihak] ?? 0) + t.sisa;
    }
    await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
            title: Text(judulPihak),
            content: SizedBox(
                width: double.maxFinite,
                child: saldo.isEmpty
                    ? const Text('Belum ada data')
                    : ListView(shrinkWrap: true, children: [
                        for (final e in saldo.entries)
                          ListTile(
                              dense: true,
                              title: Text(e.key),
                              trailing: Text(rp(e.value))),
                      ])),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Tutup'))
            ]));
  }


  Future<void> formMasterPihak(String unit) async {
    final ada = store.pihak.where((e) => e['unit'] == unit).toList();
    final aksi = await pilih<String>(
        'Master Pihak ${unit == 'TB' ? 'Toko' : 'Kayu'}',
        ['+ Tambah Pihak', ...ada.map((e) => '${e['jenis']}: ${e['nama']}')],
        (e) => e);
    if (aksi == null) return;
    if (aksi.startsWith('+')) {
      final v = await form('Tambah Pihak', [
        'Nama', 'Jenis (Customer/Supplier/Sales)', 'Termin (hari)',
        'Limit Kredit', 'Telepon',
        'Level Harga (Normal/TB LEVEL 2/TB LEVEL 1/TB TOP LEVEL)'
      ]);
      if (v != null) {
        final e = store.tambahPihak(
            v[0], v[1].trim().isEmpty ? 'Customer' : v[1].trim(), unit,
            dval(v[2]), dval(v[3]), v[4]);
        if (e == null && v.length > 5 && v[5].trim().isNotEmpty) {
          store.pihak.last['level'] = v[5].trim();
          store.save();
        }
        msg(e);
      }
    } else {
      final nama = aksi.split(': ').last;
      final piutang = store.piutangList
          .where((e) => e.pihak == nama)
          .fold<double>(0, (a, e) => a + e.sisa);
      final hutang = store.hutangList
          .where((e) => e.pihak == nama)
          .fold<double>(0, (a, e) => a + e.sisa);
      msg('$nama • piutang ${rp(piutang)} • hutang ${rp(hutang)}');
    }
  }

  Future<void> formParameter() async {
    final v = await form('Parameter Sistem', [
      'Margin Transfer Kayu ke Toko (%)', 'Toleransi Yield (%)',
      'Fast Moving (hari)', 'Slow Moving (hari)'
    ], [
      '${store.marginTransfer}', '${store.toleransiYield}',
      '${store.fastHari}', '${store.slowHari}'
    ]);
    if (v == null) return;
    store.marginTransfer = dval(v[0]);
    store.toleransiYield = dval(v[1]);
    store.fastHari = dval(v[2]);
    store.slowHari = dval(v[3]);
    store.catatAudit('PARAMETER', 'SISTEM', 'Parameter diubah');
    store.save();
    msg('Parameter tersimpan');
  }

  Future<void> formNota(bool beli) async {
    final v = await form(beli ? 'Nota Pembelian' : 'Nota Penjualan', [
      beli ? 'Supplier' : 'Customer',
      'Baris 1: Nama Barang|Qty|Harga', 'Baris 2 (boleh kosong)',
      'Baris 3 (boleh kosong)', 'Baris 4 (boleh kosong)',
      'Kredit? (y/n)', 'Tempo (hari)'
    ]);
    if (v == null) return;
    final baris = <List<dynamic>>[];
    for (final line in v.sublist(1, 5)) {
      if (line.trim().isEmpty) continue;
      final x = line.split('|');
      if (x.length < 3) return msg('Format baris salah: $line');
      baris.add([x[0].trim(), dval(x[1]), dval(x[2])]);
    }
    msg(store.notaToko(beli, v[0], baris, kredit(v[5]), dval(v[6])));
  }

  Future<void> formImpor() async {
    final v = await form('Impor iPOS (CSV titik-koma)', [
      'Tempel baris: TIPE;SKU;QTY;HARGA;PIHAK'
    ]);
    if (v == null) return;
    final (masuk, dilewati, galat) = store.imporCsv(v[0]);
    msg('Impor: $masuk masuk, $dilewati duplikat dilewati'
        '${galat.isEmpty ? '' : ' • $galat'}');
  }


  Future<void> formDokumen(String jenis) async {
    final terbuka = store.dokumen
        .where((e) => e['jenis'] == jenis && e['status'] == 'TERBUKA')
        .toList();
    final aksi = await pilih<String>(
        jenis == 'PO' ? 'Purchase Order' : 'Sales Order',
        [
          '+ Buat $jenis Baru',
          ...terbuka.map((e) => 'Posting ${e['id']} • ${e['pihak']}')
        ],
        (e) => e);
    if (aksi == null) return;
    if (aksi.startsWith('+')) {
      final v = await form('Buat $jenis', [
        jenis == 'PO' ? 'Supplier' : 'Customer',
        'Baris 1: Nama|Qty|Harga (0=harga level)',
        'Baris 2 (boleh kosong)', 'Baris 3 (boleh kosong)'
      ]);
      if (v == null) return;
      final baris = <List<dynamic>>[];
      for (final line in v.sublist(1)) {
        if (line.trim().isEmpty) continue;
        final x = line.split('|');
        if (x.length < 3) return msg('Format baris salah: $line');
        baris.add([x[0].trim(), dval(x[1]), dval(x[2])]);
      }
      msg(store.buatDokumen(jenis, v[0], baris));
    } else {
      final id = aksi.split(' ')[1];
      final d = store.dokumen.firstWhere((e) => e['id'] == id);
      final v = await form('Posting $id', ['Kredit? (y/n)', 'Tempo (hari)'],
          ['n', '30']);
      if (v != null) {
        msg(store.postingDokumen(d, kredit(v[0]), dval(v[1])) ??
            '$id selesai diposting');
      }
    }
  }

  Future<void> formTransferGudang() async {
    final p = await pilih<Product>('Pilih Barang', store.products,
        (e) => '${e.nama} • gudang ${e.gudang} • stok ${qtyFmt(e.stok)}');
    if (p == null) return;
    final v = await form('Transfer Gudang ${p.nama}', [
      'Gudang Tujuan', 'Qty',
      'Satuan Besar (mis. dus, boleh kosong)', 'Isi per Satuan Besar'
    ], ['', '', p.satuanBesar, '${p.isiSatuan}']);
    if (v == null) return;
    if (v[2].trim().isNotEmpty) {
      p.satuanBesar = v[2].trim();
      p.isiSatuan = dval(v[3]) <= 0 ? 1 : dval(v[3]);
    }
    msg(store.transferGudang(p, v[0].trim(), dval(v[1])));
  }


  Future<Product?> pilihBarangAutocomplete(String judul) {
    var hasil = store.cariBarang('');
    return showDialog<Product>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(judul),
          content: SizedBox(
            width: 320,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                    labelText: 'Ketik nama barang',
                    prefixIcon: Icon(Icons.search)),
                onChanged: (q) =>
                    setDlg(() => hasil = store.cariBarang(q)),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: hasil.length > 8 ? 8 : hasil.length,
                  itemBuilder: (_, i) => ListTile(
                    dense: true,
                    title: Text(hasil[i].nama),
                    subtitle: Text(
                        'stok ${qtyFmt(hasil[i].stok)} ${hasil[i].satuan} • ${rp(hasil[i].hargaJual)}'),
                    onTap: () => Navigator.pop(ctx, hasil[i]),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> formSkuBaru() async {
    final v = await form('Tambah Barang Toko', [
      'Nama Barang', 'Satuan', 'Kategori', 'Harga Jual',
      'Stok Minimum', 'Safety Stock', 'Lead Time (hari)'
    ]);
    if (v == null) return;
    final idBaru = 'BRG-${store.products.length + 1}';
    msg(store.tambahSku(Product(idBaru, v[0], v[1],
        kategori: v[2],
        hargaJual: dval(v[3]),
        minStock: dval(v[4]),
        safetyStock: dval(v[5]),
        leadTime: dval(v[6]).round())));
  }

  Future<void> formLogBaru() async {
    final v = await form('Register Log', [
      'Supplier', 'Jenis Kayu', 'Grade', 'Panjang (m)', 'Dia Pangkal (cm)',
      'Dia Ujung (cm)', 'Volume Final m3 (0=Smalian)', 'Harga Beli', 'Angkut',
      'Bongkar', 'Biaya Langsung Lain', 'QC (PASS/HOLD/REJECT)',
      'Kredit? (y/n)', 'Tempo (hari)'
    ]);
    if (v == null) return;
    msg(store.registerLog(
        LogKayu(store.nextId('LOG'), v[1], v[2], dval(v[3]), dval(v[4]),
            dval(v[5]), dval(v[6]), dval(v[7]), 0,
            supplier: v[0],
            angkut: dval(v[8]),
            bongkar: dval(v[9]),
            biayaLain: dval(v[10]),
            qc: v[11].trim().isEmpty ? 'PASS' : v[11].trim().toUpperCase()),
        kredit(v[12]),
        dval(v[13])));
  }

  Future<void> formBatchBaru() async {
    final v = await form('Batch Balok/Papan', [
      'Nama', 'Qty', 'Satuan', 'Volume m3', 'Total Biaya',
      'QC (PASS/HOLD/REJECT)'
    ]);
    if (v == null) return;
    store.outputs.add(OutputKayu(store.nextId('BAT'), 'AWAL', 'BATCH', v[0],
        dval(v[1]), v[2], dval(v[3]), dval(v[4]),
        qc: v[5].trim().isEmpty ? 'PASS' : v[5].trim().toUpperCase()));
    store.save();
  }

  Future<void> formWoBaru() async {
    final v = await form('Work Order', [
      'Produk Target', 'Spesifikasi', 'Qty Target', 'Biaya Konversi Awal',
      'Overhead'
    ]);
    if (v == null) return;
    store.wos.add(WorkOrder(store.nextId('WO'), v[0], v[1], dval(v[2]),
        biayaKonversi: dval(v[3]), overhead: dval(v[4])));
    store.save();
  }

  Future<void> pintuWo(String aksi) async {
    final w = await pilih<WorkOrder>(
        'Pilih WO Berjalan',
        store.wos.where((e) => e.status == 'BUKA').toList(),
        (e) => '${e.produk} (${e.id})');
    if (w == null) return;
    if (aksi == 'bahan') {
      final log = await pilih<LogKayu>(
          'Pilih Log',
          store.logs.where((e) => e.sisaVol > 0).toList(),
          (e) => '${e.jenis} ${e.grade} sisa ${e.sisaVol.toStringAsFixed(3)} m3');
      if (log == null) return;
      final v = await form('Keluarkan Bahan ke WO', ['Volume m3']);
      if (v != null) msg(store.keluarkanBahan(w, log, dval(v[0])));
    }
    if (aksi == 'tahap') {
      final v = await form('Tahap Produksi', [
        'Tahap (Belah/Potong/Kering/Serut/Finishing/QC/Rework)', 'Biaya Tahap'
      ]);
      if (v != null) msg(store.tambahTahap(w, v[0], dval(v[1])));
    }
    if (aksi == 'hasil') {
      final v = await form('Tutup WO — Hasil Produksi', [
        'Output 1: KATEGORI|Nama|Qty|Satuan|Volume|NilaiJual|QC',
        'Output 2 (boleh kosong)', 'Output 3 (boleh kosong)',
        'Output 4 (boleh kosong)'
      ]);
      if (v == null) return;
      final outs = <List<dynamic>>[];
      for (final line in v) {
        if (line.trim().isEmpty) continue;
        final x = line.split('|');
        if (x.length < 6) return msg('Format output salah: $line');
        outs.add([
          x[0].trim(), x[1].trim(), dval(x[2]), x[3].trim(), dval(x[4]),
          dval(x[5]), x.length > 6 ? x[6].trim() : 'PASS'
        ]);
      }
      msg(store.tutupWo(w, outs));
    }
  }

  Future<void> pintuOutput(String aksi) async {
    final o = await pilih<OutputKayu>(
        'Pilih Output / Batch',
        store.outputs.where((e) => e.sisaQty > 0).toList(),
        (e) => '${e.nama} sisa ${qtyFmt(e.sisaQty)} ${e.satuan}');
    if (o == null) return;
    if (aksi == 'jual') {
      final v = await form('Jual Kayu Langsung', [
        'Customer', 'Qty', 'Harga Satuan', 'Kredit? (y/n)', 'Tempo (hari)'
      ]);
      if (v != null) {
        msg(store.jualKayuLangsung(
            o, v[0], dval(v[1]), dval(v[2]), kredit(v[3]), dval(v[4])));
      }
    }
    if (aksi == 'transfer') {
      final p = await pilih<Product>(
          'SKU Toko Tujuan', store.products, (e) => '${e.nama} (${e.sku})');
      if (p == null) return;
      final v = await form(
          'Transfer ke Gudang Toko (margin ${store.marginTransfer}%)', ['Qty']);
      if (v != null) msg(store.transferKeToko(o, p.sku, dval(v[0])));
    }
    if (aksi == 'qc') {
      final v = await form('QC Output ${o.id}', ['QC (PASS/HOLD/REJECT)'], [o.qc]);
      if (v == null) return;
      o.qc = v[0].trim().toUpperCase();
      store.catatAudit('QC_OUTPUT', o.id, o.qc);
      store.save();
    }
  }

  Widget toko() {
    final daftar = store.cariBarang(cariToko);
    return ListView(padding: const EdgeInsets.all(12), children: [
      const Text('Gudang Toko — Moving Average',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      gridKotak([
        kotak(Icons.inventory_2, 'Barang Baru', formSkuBaru),
        kotak(Icons.shopping_cart, 'Beli', () => pintuSku('beli')),
        kotak(Icons.point_of_sale, 'Jual', () => pintuSku('jual')),
        kotak(Icons.assignment_return, 'Retur', () => pintuSku('retur')),
        kotak(Icons.fact_check, 'Opname', () => pintuSku('opname')),
        kotak(Icons.swap_horiz, 'Mutasi Stok', () => daftarMutasi('TB')),
        kotak(Icons.receipt_long, 'Piutang',
            () => daftarBayar('Piutang Customer Toko',
                store.piutangList.where((e) => e.unit == 'TB').toList())),
        kotak(Icons.payments, 'Hutang',
            () => daftarBayar('Hutang Supplier Toko',
                store.hutangList.where((e) => e.unit == 'TB').toList())),
        kotak(Icons.local_shipping, 'Supplier',
            () => daftarPihak('Supplier Toko',
                store.hutangList.where((e) => e.unit == 'TB').toList())),
        kotak(Icons.people, 'Customer',
            () => daftarPihak('Customer Toko',
                store.piutangList.where((e) => e.unit == 'TB').toList())),
        kotak(Icons.menu_book, 'Kartu Stok', () => pintuSku('kartu')),
        kotak(Icons.playlist_add, 'Stok Awal', () => pintuSku('awal')),
        kotak(Icons.receipt, 'Nota Beli', () => formNota(true)),
        kotak(Icons.receipt_long, 'Nota Jual', () => formNota(false)),
        kotak(Icons.contacts, 'Master Pihak', () => formMasterPihak('TB')),
        kotak(Icons.upload_file, 'Impor iPOS', formImpor),
        kotak(Icons.shopping_bag, 'PO Beli', () => formDokumen('PO')),
        kotak(Icons.sell, 'SO Jual', () => formDokumen('SO')),
        kotak(Icons.warehouse, 'Gudang', formTransferGudang),
        kotak(Icons.lock_clock, 'Tutup Periode', () async {
          msg(store.tutupPeriodeBulanIni() ?? 'Periode bulan ini ditutup');
        }),
      ]),
      const SizedBox(height: 8),
      cari('Cari barang / SKU / kategori',
          (s) => setState(() => cariToko = s)),
      for (final p in daftar)
        Card(
            child: ListTile(
          title: Text('${p.nama} (${p.sku})${p.aktif ? '' : ' [nonaktif]'}'),
          subtitle: Text(
              'Stok ${qtyFmt(p.stok)} ${p.satuan} • HPP ${rp(p.hpp)} • jual ${rp(p.hargaJual)}\n${store.statusGerak(p)} • ROP ${qtyFmt(store.rop(p))}${store.perluReorder(p) ? ' • REORDER' : ''}'),
          trailing: PopupMenuButton<String>(
              onSelected: (a) async {
                if (a == 'beli') {
                  final v = await form('Pembelian ${p.nama}', [
                    'Supplier', 'Qty', 'Harga Satuan', 'Diskon', 'Angkut',
                    'Biaya Lain', 'Kredit? (y/n)', 'Tempo (hari)'
                  ]);
                  if (v != null) {
                    msg(store.beliToko(p, v[0], dval(v[1]), dval(v[2]),
                        dval(v[3]), dval(v[4]), dval(v[5]), kredit(v[6]),
                        dval(v[7])));
                  }
                }
                if (a == 'jual') {
                  final v = await form('Penjualan ${p.nama}', [
                    'Customer', 'Qty', 'Harga Satuan', 'Diskon',
                    'Kredit? (y/n)', 'Tempo (hari)'
                  ], ['', '', '${p.hargaJual.round()}', '0', 'n', '30']);
                  if (v != null) {
                    msg(store.jualToko(p, v[0], dval(v[1]), dval(v[2]),
                        dval(v[3]), kredit(v[4]), dval(v[5])));
                  }
                }
                if (a == 'returJual') {
                  final v = await form('Retur Penjualan ${p.nama}',
                      ['Customer', 'Qty', 'Harga Satuan']);
                  if (v != null) {
                    msg(store.returJualToko(
                        p, v[0], dval(v[1]), dval(v[2])));
                  }
                }
                if (a == 'returBeli') {
                  final v = await form('Retur Pembelian ${p.nama}',
                      ['Supplier', 'Qty', 'Harga Satuan']);
                  if (v != null) {
                    msg(store.returBeliToko(
                        p, v[0], dval(v[1]), dval(v[2])));
                  }
                }
                if (a == 'opname') {
                  final v = await form('Penyesuaian Stok ${p.nama}',
                      ['Selisih (+/-)', 'Alasan']);
                  if (v != null) {
                    msg(store.penyesuaianStok(p, dval(v[0]), v[1]));
                  }
                }
                if (a == 'edit') {
                  final v = await form('Edit Master ${p.sku}', [
                    'Nama Barang', 'Satuan', 'Kategori', 'Harga Jual',
                    'Stok Minimum', 'Safety Stock', 'Lead Time (hari)',
                    'Aktif? (y/n)'
                  ], [
                    p.nama, p.satuan, p.kategori, '${p.hargaJual.round()}',
                    '${p.minStock}', '${p.safetyStock}', '${p.leadTime}',
                    p.aktif ? 'y' : 'n'
                  ]);
                  if (v == null) return;
                  p
                    ..nama = v[0]
                    ..satuan = v[1]
                    ..kategori = v[2]
                    ..hargaJual = dval(v[3])
                    ..minStock = dval(v[4])
                    ..safetyStock = dval(v[5])
                    ..leadTime = dval(v[6]).round()
                    ..aktif = kredit(v[7]);
                  store.save();
                }
                if (a == 'kartu') {
                  final mutasi = store.aktif
                      .where((e) => e.ref == p.sku)
                      .map((e) =>
                          '${tglFmt(e.tanggal)} ${e.tipe} qty ${qtyFmt(e.qty)} ${rp(e.nilai)}')
                      .join('\n');
                  if (!mounted) return;
                  await showDialog<void>(
                      context: context,
                      builder: (c) => AlertDialog(
                          title: Text('Kartu Stok ${p.nama}'),
                          content: SingleChildScrollView(
                              child: Text(mutasi.isEmpty
                                  ? 'Belum ada mutasi'
                                  : mutasi)),
                          actions: [
                            FilledButton(
                                onPressed: () => Navigator.pop(c),
                                child: const Text('Tutup'))
                          ]));
                }
              },
              itemBuilder: (_) => const [
                    PopupMenuItem(value: 'beli', child: Text('Pembelian')),
                    PopupMenuItem(value: 'jual', child: Text('Penjualan')),
                    PopupMenuItem(
                        value: 'returJual', child: Text('Retur Penjualan')),
                    PopupMenuItem(
                        value: 'returBeli', child: Text('Retur Pembelian')),
                    PopupMenuItem(
                        value: 'opname', child: Text('Penyesuaian Stok')),
                    PopupMenuItem(value: 'kartu', child: Text('Kartu Stok')),
                    PopupMenuItem(value: 'edit', child: Text('Edit Master')),
                  ]),
        )),
    ]);
  }

  Widget kayu() {
    bool cocok(String s) =>
        s.toLowerCase().contains(cariKayu.toLowerCase());
    return ListView(padding: const EdgeInsets.all(12), children: [
      const Text('Gudang Kayu — Log, WO, Output',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      gridKotak([
        kotak(Icons.forest, 'Log Baru', formLogBaru),
        kotak(Icons.layers, 'Batch', formBatchBaru),
        kotak(Icons.precision_manufacturing, 'WO Baru', formWoBaru),
        kotak(Icons.output, 'Bahan WO', () => pintuWo('bahan')),
        kotak(Icons.ios_share, 'Hasil WO', () => pintuWo('hasil')),
        kotak(Icons.timeline, 'Tahap WO', () => pintuWo('tahap')),
        kotak(Icons.point_of_sale, 'Jual Output', () => pintuOutput('jual')),
        kotak(Icons.storefront, 'Transfer Toko',
            () => pintuOutput('transfer')),
        kotak(Icons.verified, 'QC Output', () => pintuOutput('qc')),
        kotak(Icons.swap_horiz, 'Mutasi Stok', () => daftarMutasi('WK')),
        kotak(Icons.receipt_long, 'Piutang Kayu',
            () => daftarBayar('Piutang Customer Kayu',
                store.piutangList.where((e) => e.unit == 'WK').toList())),
        kotak(Icons.payments, 'Hutang Log',
            () => daftarBayar('Hutang Supplier Log',
                store.hutangList.where((e) => e.unit == 'WK').toList())),
        kotak(Icons.contacts, 'Master Pihak', () => formMasterPihak('WK')),
        kotak(Icons.tune, 'Parameter', formParameter),
        kotak(Icons.upload_file, 'Impor iPOS', formImpor),
        kotak(Icons.account_balance_wallet, 'Kas / Biaya', () async {
          final v = await form('Kas Keluar Kayu', ['Untuk', 'Nilai', 'Keterangan']);
          if (v != null) {
            msg(store.catatKas('KAS_KELUAR', v[0], dval(v[1]), v[2]));
          }
        }),
      ]),
      const SizedBox(height: 8),
      cari('Cari log / WO / output', (s) => setState(() => cariKayu = s)),
      judul('Log — Gudang Kayu'),
      for (final l in store.logs.where((e) => cocok('${e.jenis} ${e.id}')))
        Card(
            child: ListTile(
          title: Text('${l.jenis} ${l.grade} (${l.id})'),
          subtitle: Text(
              '${l.supplier} • ${tglFmt(l.tanggalTerima)} • QC ${l.qc}\nVol ${l.volume.toStringAsFixed(3)} m3 • sisa ${l.sisaVol.toStringAsFixed(3)} • landed ${rp(l.landed)} • ${rp(l.costPerM3)}/m3 • ${l.status}'),
          trailing: PopupMenuButton<String>(
              onSelected: (a) async {
                if (a == 'qc') {
                  final v = await form('QC Log ${l.id}', ['QC (PASS/HOLD/REJECT)'],
                      [l.qc]);
                  if (v == null) return;
                  l.qc = v[0].trim().toUpperCase();
                  store.catatAudit('QC_LOG', l.id, l.qc);
                  store.save();
                }
                if (a == 'hapus') {
                  if (l.volTerpakai > 0) {
                    return msg('Log sudah terpakai, tidak bisa dihapus');
                  }
                  store.logs.remove(l);
                  store.catatAudit('HAPUS_LOG', l.id, 'Belum terpakai');
                  store.save();
                }
              },
              itemBuilder: (_) => const [
                    PopupMenuItem(value: 'qc', child: Text('Ubah QC')),
                    PopupMenuItem(value: 'hapus', child: Text('Hapus Log')),
                  ]),
        )),
      judul('Work Order'),
      for (final w in store.wos.where((e) => cocok('${e.produk} ${e.id}')))
        Card(
            child: ListTile(
          title: Text('${w.produk} (${w.id}) — ${w.status}'),
          subtitle: Text(
              '${w.spek} • bahan ${w.volBahan.toStringAsFixed(3)} m3 / ${rp(w.biayaBahan)}\nkonversi ${rp(w.biayaKonversi)} • overhead ${rp(w.overhead)} • total ${rp(w.totalBiaya)}'
              '${w.sumberLog.isEmpty ? '' : '\nsumber: ${w.sumberLog.join(', ')}'}'
              '${w.tahapan.isEmpty ? '' : '\ntahap: ${w.tahapan.join(' • ')}'}'),
          trailing: w.status == 'BUKA'
              ? PopupMenuButton<String>(
                  onSelected: (a) async {
                    if (a == 'bahan') {
                      final tersedia = store.logs
                          .where((e) => e.sisaVol > 0)
                          .map((e) =>
                              '${e.id} sisa ${e.sisaVol.toStringAsFixed(3)}')
                          .join(', ');
                      if (tersedia.isEmpty) return msg('Belum ada log tersedia');
                      final v = await form('Keluarkan Bahan ke WO',
                          ['LOG_ID ($tersedia)', 'Volume m3']);
                      if (v == null) return;
                      final log = store.logs
                          .where((e) => e.id == v[0].trim())
                          .firstOrNull;
                      msg(log == null
                          ? 'LOG_ID tidak ditemukan'
                          : store.keluarkanBahan(w, log, dval(v[1])));
                    }
                    if (a == 'batch') {
                      final tersedia = store.outputs
                          .where((e) => e.sisaVol > 0 && e.bisaDijual)
                          .map((e) =>
                              '${e.id} ${e.nama} sisa ${e.sisaVol.toStringAsFixed(3)}')
                          .join(', ');
                      if (tersedia.isEmpty) {
                        return msg('Belum ada batch/sisa tersedia');
                      }
                      final v = await form('Pakai Batch/Sisa ke WO',
                          ['ID Batch ($tersedia)', 'Volume m3']);
                      if (v == null) return;
                      final o = store.outputs
                          .where((e) => e.id == v[0].trim())
                          .firstOrNull;
                      msg(o == null
                          ? 'ID batch tidak ditemukan'
                          : store.pakaiBatchKeWo(w, o, dval(v[1])));
                    }
                    if (a == 'tahap') {
                      final v = await form('Tahap Produksi', [
                        'Tahap (Belah/Potong/Kering/Serut/Finishing/QC/Rework)',
                        'Biaya Tahap'
                      ]);
                      if (v != null) {
                        msg(store.tambahTahap(w, v[0], dval(v[1])));
                      }
                    }
                    if (a == 'biaya') {
                      final v = await form('Tambah Biaya WO',
                          ['Tambah Konversi', 'Tambah Overhead']);
                      if (v == null) return;
                      w.biayaKonversi += dval(v[0]);
                      w.overhead += dval(v[1]);
                      store.save();
                    }
                    if (a == 'tutup') {
                      final v = await form('Tutup WO — Hasil Produksi', [
                        'Output 1: KATEGORI|Nama|Qty|Satuan|Volume|NilaiJual|QC',
                        'Output 2 (boleh kosong)',
                        'Output 3 (boleh kosong)',
                        'Output 4 (boleh kosong)'
                      ]);
                      if (v == null) return;
                      final outs = <List<dynamic>>[];
                      for (final line in v) {
                        if (line.trim().isEmpty) continue;
                        final x = line.split('|');
                        if (x.length < 6) {
                          return msg('Format output salah: $line');
                        }
                        outs.add([
                          x[0].trim(), x[1].trim(), dval(x[2]), x[3].trim(),
                          dval(x[4]), dval(x[5]),
                          x.length > 6 ? x[6].trim() : 'PASS'
                        ]);
                      }
                      msg(store.tutupWo(w, outs));
                    }
                  },
                  itemBuilder: (_) => const [
                        PopupMenuItem(
                            value: 'bahan', child: Text('Keluarkan Bahan Log')),
                        PopupMenuItem(
                            value: 'batch', child: Text('Pakai Batch/Sisa')),
                        PopupMenuItem(
                            value: 'tahap', child: Text('Tahap Produksi')),
                        PopupMenuItem(
                            value: 'biaya', child: Text('Tambah Biaya')),
                        PopupMenuItem(
                            value: 'tutup',
                            child: Text('Hasil Produksi & Tutup WO')),
                      ])
              : null,
        )),
      judul('Stok Output & Batch — Gudang Kayu'),
      for (final o in store.outputs.where((e) => cocok('${e.nama} ${e.id}')))
        Card(
            child: ListTile(
          title: Text('${o.nama} [${o.kategori}] QC ${o.qc}'),
          subtitle: Text(
              '${o.id} • sisa ${qtyFmt(o.sisaQty)} ${o.satuan} / ${o.sisaVol.toStringAsFixed(3)} m3\ncost ${rp(o.costSatuan)}/${o.satuan} • ${rp(o.costPerM3)}/m3 • WO ${o.woId}'
              '${o.sumber.isEmpty ? '' : '\nsumber: ${o.sumber}'}'),
          trailing: PopupMenuButton<String>(
              onSelected: (a) async {
                if (a == 'jual') {
                  final v = await form('Jual Kayu Langsung', [
                    'Customer', 'Qty', 'Harga Satuan', 'Kredit? (y/n)',
                    'Tempo (hari)'
                  ]);
                  if (v != null) {
                    msg(store.jualKayuLangsung(o, v[0], dval(v[1]),
                        dval(v[2]), kredit(v[3]), dval(v[4])));
                  }
                }
                if (a == 'transfer') {
                  final v = await form(
                      'Transfer ke Gudang Toko (margin ${store.marginTransfer}%)',
                      ['SKU_TB Tujuan', 'Qty']);
                  if (v != null) {
                    msg(store.transferKeToko(o, v[0].trim(), dval(v[1])));
                  }
                }
                if (a == 'qc') {
                  final v = await form(
                      'QC Output ${o.id}', ['QC (PASS/HOLD/REJECT)'], [o.qc]);
                  if (v == null) return;
                  o.qc = v[0].trim().toUpperCase();
                  store.catatAudit('QC_OUTPUT', o.id, o.qc);
                  store.save();
                }
              },
              itemBuilder: (_) => const [
                    PopupMenuItem(value: 'jual', child: Text('Jual Langsung')),
                    PopupMenuItem(
                        value: 'transfer', child: Text('Transfer ke Toko')),
                    PopupMenuItem(value: 'qc', child: Text('Ubah QC')),
                  ]),
        )),
    ]);
  }


  List<(String, DateTime, DateTime)> _periodeBanding() {
    final n = DateTime.now();
    final hari = DateTime(n.year, n.month, n.day);
    return [
      ('Hari Ini', hari, hari.add(const Duration(days: 1))),
      ('Kemarin', hari.subtract(const Duration(days: 1)), hari),
      ('Bulan Ini', DateTime(n.year, n.month), DateTime(n.year, n.month + 1)),
      ('Bulan Lalu', DateTime(n.year, n.month - 1), DateTime(n.year, n.month)),
      ('Tahun Ini', DateTime(n.year), DateTime(n.year + 1)),
      ('Tahun Lalu', DateTime(n.year - 1), DateTime(n.year)),
    ];
  }

  String _teksPeriode(DateTime awal, DateTime akhir) {
    final r = store.ringkasPeriode(awal, akhir);
    return 'omset ${rp(r['omset']!)} • modal/HPP ${rp(r['hpp']!)} • '
        'laba kotor ${rp(r['labaKotor']!)} • margin ${r['margin']!.toStringAsFixed(1)}% • '
        'beli ${rp(r['beli']!)} • biaya ${rp(r['biaya']!)} • '
        'laba operasi ${rp(r['labaOperasi']!)}';
  }

  Widget laporan() {
    final agingPiutang = store.aging(store.piutangList);
    final agingHutang = store.aging(store.hutangList);
    final daftar = store.trx.reversed
        .where((t) =>
            '${t.tipe} ${t.keterangan} ${t.pihak} ${t.id}'
                .toLowerCase()
                .contains(cariLaporan.toLowerCase()))
        .toList();
    return ListView(padding: const EdgeInsets.all(12), children: [
      Wrap(spacing: 8, children: [
        FilledButton.icon(
            icon: const Icon(Icons.copy),
            label: const Text('Salin Backup'),
            onPressed: () async {
              await Clipboard.setData(
                  ClipboardData(text: store.backupJson()));
              msg('Backup JSON tersalin');
            }),
        OutlinedButton.icon(
            icon: const Icon(Icons.restore),
            label: const Text('Restore'),
            onPressed: () async {
              final v = await form('Restore Backup JSON', ['Tempel JSON backup']);
              if (v == null) return;
              final (error, data, ringkasan) = store.siapkanRestore(v[0]);
              if (error != null) return msg(error);
              if (!mounted) return;
              final yakin = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                      title: const Text('Timpa Data dengan Backup Ini?'),
                      content: Text(
                          'Isi backup: $ringkasan.\n\nData sekarang akan diganti seluruhnya.'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('Batal')),
                        FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Restore'))
                      ]));
              if (yakin == true) {
                msg(store.terapkanRestore(data!) ?? 'Restore berhasil');
              }
            }),
        OutlinedButton.icon(
            icon: const Icon(Icons.percent),
            label: Text('Margin Transfer ${store.marginTransfer}%'),
            onPressed: () async {
              final v = await form('Margin Transfer (%)', ['Margin %']);
              if (v == null) return;
              store.marginTransfer = dval(v[0]);
              store.save();
            }),
        OutlinedButton.icon(
            icon: const Icon(Icons.arrow_downward),
            label: const Text('Kas Masuk'),
            onPressed: () async {
              final v = await form('Kas Masuk', ['Dari', 'Nilai', 'Keterangan']);
              if (v != null) {
                msg(store.catatKas('KAS_MASUK', v[0], dval(v[1]), v[2]));
              }
            }),
        OutlinedButton.icon(
            icon: const Icon(Icons.arrow_upward),
            label: const Text('Kas Keluar'),
            onPressed: () async {
              final v =
                  await form('Kas Keluar', ['Untuk', 'Nilai', 'Keterangan']);
              if (v != null) {
                msg(store.catatKas('KAS_KELUAR', v[0], dval(v[1]), v[2]));
              }
            }),
        OutlinedButton.icon(
            icon: const Icon(Icons.store),
            label: const Text('Biaya Toko'),
            onPressed: () async {
              final v = await form(
                  'Biaya Operasional Toko', ['Akun', 'Nilai', 'Keterangan']);
              if (v != null) {
                msg(store.catatKas('BIAYA_TB', v[0], dval(v[1]), v[2]));
              }
            }),
        OutlinedButton.icon(
            icon: const Icon(Icons.forest),
            label: const Text('Biaya Kayu'),
            onPressed: () async {
              final v = await form(
                  'Biaya Operasional Kayu', ['Akun', 'Nilai', 'Keterangan']);
              if (v != null) {
                msg(store.catatKas('BIAYA_WK', v[0], dval(v[1]), v[2]));
              }
            }),
      ]),

      judul('Modal & Margin Toko per Periode'),
      card('Modal Kerja Toko Sekarang',
          'stok ${rp(store.nilaiStokToko)} + piutang - hutang = ${rp(store.modalKerjaToko)}'),
      for (final (label, a, b) in _periodeBanding())
        card(label, _teksPeriode(a, b)),
      OutlinedButton.icon(
          icon: const Icon(Icons.date_range),
          label: const Text('Bandingkan Antar Tanggal'),
          onPressed: () async {
            final v = await form('Bandingkan Antar Tanggal', [
              'Tanggal Awal (YYYY-MM-DD)', 'Tanggal Akhir (YYYY-MM-DD)',
              'Tanggal Awal Pembanding', 'Tanggal Akhir Pembanding'
            ]);
            if (v == null) return;
            DateTime? tgl(String x) => DateTime.tryParse(x.trim());
            final a1 = tgl(v[0]), a2 = tgl(v[1]), b1 = tgl(v[2]), b2 = tgl(v[3]);
            if (a1 == null || a2 == null || b1 == null || b2 == null) {
              return msg('Format tanggal YYYY-MM-DD');
            }
            msg('${_teksPeriode(a1, a2.add(const Duration(days: 1)))}\n'
                'vs ${_teksPeriode(b1, b2.add(const Duration(days: 1)))}');
          }),
      judul('Laba Rugi'),
      card('Toko: Omset / Laba Kotor / Biaya / Operasi',
          '${rp(store.omsetToko)} / ${rp(store.labaToko)} / ${rp(store.biayaToko)} / ${rp(store.labaOperasiToko)}'),
      card('Kayu: Omset / Laba Kotor / Biaya / Operasi',
          '${rp(store.omsetKayu)} / ${rp(store.labaKayu)} / ${rp(store.biayaKayu)} / ${rp(store.labaOperasiKayu)}'),
      card('Saldo Kas', rp(store.kas), Icons.wallet),
      judul('Aging Piutang ${rp(store.piutang)}'),
      for (final e in agingPiutang.entries) card(e.key, rp(e.value)),
      judul('Aging Hutang ${rp(store.hutang)}'),
      for (final e in agingHutang.entries) card(e.key, rp(e.value)),
      judul('Analisis Barang Toko'),
      for (final p in store.products)
        card('${p.nama} — ${store.statusGerak(p)}',
            'stok ${qtyFmt(p.stok)} • modal ${rp(p.stok * p.hpp)} • ${store.slowfastInfo(p)}${store.perluReorder(p) ? ' • REORDER' : ''}'),
      judul('Rendemen WO'),
      for (final w in store.wos)
        card('${w.produk} (${w.status})',
            'bahan ${w.volBahan.toStringAsFixed(2)} m3 • biaya ${rp(w.totalBiaya)}'),

      judul('Penjualan per Customer'),
      for (final e in store.agregat('JUAL_TOKO', (t) => t.pihak).entries)
        card(e.key.isEmpty ? 'Tanpa Nama' : e.key, rp(e.value)),
      for (final e in store.agregat('JUAL_KAYU', (t) => t.pihak).entries)
        card('Kayu: ${e.key.isEmpty ? 'Tanpa Nama' : e.key}', rp(e.value)),
      judul('Pembelian per Supplier'),
      for (final e in store.agregat('BELI_TOKO', (t) => t.pihak).entries)
        card(e.key.isEmpty ? 'Tanpa Nama' : e.key, rp(e.value)),
      for (final e in store.agregat('BELI_LOG', (t) => t.pihak).entries)
        card('Log: ${e.key.isEmpty ? 'Tanpa Nama' : e.key}', rp(e.value)),
      judul('Margin per SKU'),
      for (final e
          in store.agregat('JUAL_TOKO', (t) => t.ref, (t) => t.laba).entries)
        card(e.key, 'laba ${rp(e.value)}'),
      judul('Riwayat Pembayaran Terakhir'),
      for (final p in store.pembayaran.reversed.take(15))
        card('${p['pihak']} • ${p['metode']}',
            '${p['id']} • ${rp(_d(p['nilai']))} • ${p['tanggal'].toString().substring(0, 10)}'),

      judul('Akuntansi Toko — Neraca'),
      card('Aset: Kas + Piutang + Persediaan',
          '${rp(store.neracaToko()['kas']!)} + ${rp(store.neracaToko()['piutang']!)} + ${rp(store.neracaToko()['persediaan']!)} = ${rp(store.neracaToko()['aset']!)}'),
      card('Kewajiban + Modal/Laba',
          'hutang ${rp(store.neracaToko()['hutang']!)} + modal/laba ${rp(store.neracaToko()['modalLaba']!)} = ${rp(store.neracaToko()['aset']!)}'),
      judul('Buku Besar Toko'),
      for (final e in store.bukuBesarToko().entries)
        card(e.key, e.value >= 0 ? 'Debit ${rp(e.value)}' : 'Kredit ${rp(-e.value)}'),
      judul('Jurnal Terakhir'),
      for (final b in store.jurnalToko().reversed.take(15))
        card('${b['akun']} • ${b['ket']}',
            (b['debit'] as double) > 0
                ? 'Debit ${rp(b['debit'] as double)}'
                : 'Kredit ${rp(b['kredit'] as double)}'),
      if (store.snapshotTutup.isNotEmpty) judul('Snapshot Tutup Periode'),
      for (final sn in store.snapshotTutup)
        card('Periode ${sn['periode']}',
            'aset ${rp(_d(sn['aset']))} • hutang ${rp(_d(sn['hutang']))} • modal/laba ${rp(_d(sn['modalLaba']))}'),

      if (store.peringatan().isNotEmpty) judul('Peringatan Otomatis'),
      for (final w in store.peringatan()) card(w, ''),
      judul('Aturan Validasi'),
      for (final a in store.aturanValidasi()) card(a, ''),
      if (store.outputs.isNotEmpty) judul('Genealogy Kayu'),
      for (final o in store.outputs)
        card(store.genealogyOutput(o), 'sisa ${qtyFmt(o.sisaQty)} • QC ${o.qc}'),
      judul('Audit Terakhir'),
      for (final a in store.audit.reversed.take(10))
        card('${a['aksi']} • ${a['record']}', '${a['alasan']}'),
      judul('Transaksi & Ledger'),
      cari('Cari transaksi', (s) => setState(() => cariLaporan = s)),
      for (final t in daftar)
        Card(
            child: ListTile(
          title: Text(
              '${t.tipe} • ${t.keterangan}${t.aktif ? '' : ' [VOID]'}'),
          subtitle: Text(
              '${t.id} • ${tglFmt(t.tanggal)} • ${t.pihak} • nilai ${rp(t.nilai)}'
              '${t.hpp > 0 ? ' • HPP ${rp(t.hpp)} • laba ${rp(t.laba)}' : ''}'
              '${t.sisa > 0 && t.aktif ? ' • sisa ${rp(t.sisa)} ${t.statusBayar}${t.jatuhTempo != null ? ' tempo ${tglFmt(t.jatuhTempo!)}' : ''}' : ''}'),
          trailing: t.aktif
              ? PopupMenuButton<String>(
                  onSelected: (a) async {
                    if (a == 'bayar') {
                      final v = await form('Pembayaran ${t.tipe}',
                          ['Nilai Bayar (sisa ${rp(t.sisa)})']);
                      if (v != null) store.bayar(t, dval(v[0]));
                    }
                    if (a == 'batal') {
                      final v = await form(
                          'Batalkan ${t.tipe} (transaksi pembalik)',
                          ['Alasan Pembatalan']);
                      if (v != null) msg(store.batalkan(t, v[0]));
                    }
                  },
                  itemBuilder: (_) => [
                        if (t.sisa > 0)
                          const PopupMenuItem(
                              value: 'bayar', child: Text('Bayar')),
                        const PopupMenuItem(
                            value: 'batal',
                            child: Text('Batalkan (Pembalik)')),
                      ])
              : null,
        )),
    ]);
  }
}

class _DonutPainter extends CustomPainter {
  final double pToko;
  _DonutPainter(this.pToko);
  @override
  void paint(Canvas c, Size s) {
    final rect = Offset.zero & s;
    final dasar = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..color = const Color(0xFFFF8A5C);
    c.drawArc(rect.deflate(8), -pi / 2, pi * 2, false, dasar);
    final toko = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF35B6FF);
    c.drawArc(rect.deflate(8), -pi / 2, pi * 2 * pToko.clamp(0, 1), false, toko);
  }

  @override
  bool shouldRepaint(_DonutPainter lama) => lama.pToko != pToko;
}

class _CincinPainter extends CustomPainter {
  final double p;
  final Color warna;
  _CincinPainter(this.p, this.warna);
  @override
  void paint(Canvas c, Size s) {
    final rect = Offset.zero & s;
    c.drawArc(
        rect.deflate(7),
        -pi / 2,
        pi * 2,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 11
          ..color = const Color(0xFF123A7D));
    c.drawArc(
        rect.deflate(7),
        -pi / 2,
        pi * 2 * p.clamp(0, 1),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 11
          ..strokeCap = StrokeCap.round
          ..color = warna);
  }

  @override
  bool shouldRepaint(_CincinPainter lama) => lama.p != p || lama.warna != warna;
}

class _RadarPainter extends CustomPainter {
  final List<double> skor;
  _RadarPainter(this.skor);
  Offset _titik(Size s, int i, double r) {
    final a = -pi / 2 + i * pi / 3;
    return Offset(s.width / 2 + cos(a) * r, s.height / 2 + sin(a) * r);
  }

  @override
  void paint(Canvas c, Size s) {
    final rMaks = min(s.width, s.height) / 2 - 4;
    for (final f in [1.0, 0.66, 0.33]) {
      final jalur = Path();
      for (var i = 0; i < 6; i++) {
        final t = _titik(s, i, rMaks * f);
        i == 0 ? jalur.moveTo(t.dx, t.dy) : jalur.lineTo(t.dx, t.dy);
      }
      jalur.close();
      c.drawPath(
          jalur,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = const Color(0xFF2A5AA8));
    }
    final isi = Path();
    for (var i = 0; i < 6; i++) {
      final t = _titik(s, i, rMaks * skor[i].clamp(0, 100) / 100);
      i == 0 ? isi.moveTo(t.dx, t.dy) : isi.lineTo(t.dx, t.dy);
    }
    isi.close();
    c.drawPath(isi, Paint()..color = const Color(0x7335E0A1));
    c.drawPath(
        isi,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xFF35E0A1));
  }

  @override
  bool shouldRepaint(_RadarPainter lama) => lama.skor != skor;
}

class _TrenPainter extends CustomPainter {
  final List<double> toko, kayu;
  _TrenPainter(this.toko, this.kayu);
  void _garis(Canvas c, Size s, List<double> data, double maks, Color warna) {
    if (data.length < 2) return;
    final jalur = Path();
    for (var i = 0; i < data.length; i++) {
      final x = s.width * i / (data.length - 1);
      final y = s.height - 4 - (s.height - 10) * (data[i] / maks).clamp(0, 1);
      i == 0 ? jalur.moveTo(x, y) : jalur.lineTo(x, y);
      c.drawCircle(Offset(x, y), 2.5, Paint()..color = warna);
    }
    c.drawPath(
        jalur,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = warna);
  }

  @override
  void paint(Canvas c, Size s) {
    final maks = [...toko, ...kayu].fold<double>(1, (a, e) => max(a, e));
    _garis(c, s, toko, maks, const Color(0xFF35B6FF));
    _garis(c, s, kayu, maks, const Color(0xFFFF8A5C));
  }

  @override
  bool shouldRepaint(_TrenPainter lama) =>
      lama.toko != toko || lama.kayu != kayu;
}
