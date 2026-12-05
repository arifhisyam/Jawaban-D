import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import 'firebase_options.dart'; // dibuat otomatis oleh: flutterfire configure

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const AbsensiApp());
}

class AbsensiApp extends StatelessWidget {
  const AbsensiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Presensi Pegawai',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF5B9BD5)),
      home: const LoginPage(),
    );
  }
}

/// Masuk sederhana dengan nama pegawai (tanpa password).
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _nama = TextEditingController();

  @override
  void dispose() {
    _nama.dispose();
    super.dispose();
  }

  void _lanjut() {
    final nama = _nama.text.trim();
    if (nama.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama pegawai wajib diisi')),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PresensiPage(nama: nama)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Login Pegawai')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            TextField(
              controller: _nama,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nama pegawai',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _lanjut(),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: _lanjut, child: const Text('LOGIN')),
            ),
          ],
        ),
      ),
    );
  }
}

class PresensiPage extends StatefulWidget {
  const PresensiPage({super.key, required this.nama});

  final String nama;

  @override
  State<PresensiPage> createState() => _PresensiPageState();
}

class _PresensiPageState extends State<PresensiPage> {
  final _absensi = FirebaseFirestore.instance.collection('absensi');
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _riwayat;
  bool _loading = false;
  String? _lokasiTerakhir;

  @override
  void initState() {
    super.initState();
    _riwayat = _absensi.where('nama', isEqualTo: widget.nama).snapshots();
  }

  String _dua(int n) => n.toString().padLeft(2, '0');

  String _tanggal(DateTime d) => '${d.year}-${_dua(d.month)}-${_dua(d.day)}';

  String _id(String tanggal, String jenis) {
    final nama = widget.nama.toLowerCase().replaceAll('/', '-');
    return '${nama}_${tanggal}_$jenis';
  }

  Future<Position> _ambilLokasi() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw 'GPS belum aktif. Aktifkan lokasi lalu coba lagi.';
    }
    var izin = await Geolocator.checkPermission();
    if (izin == LocationPermission.denied) {
      izin = await Geolocator.requestPermission();
    }
    if (izin == LocationPermission.denied) {
      throw 'Izin lokasi ditolak.';
    }
    if (izin == LocationPermission.deniedForever) {
      throw 'Izin lokasi diblokir. Buka pengaturan aplikasi untuk mengizinkan.';
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 20),
      ),
    );
  }

  Future<void> _absen(String jenis) async {
    setState(() => _loading = true);
    try {
      final posisi = await _ambilLokasi();
      final tanggal = _tanggal(DateTime.now());
      final ref = _absensi.doc(_id(tanggal, jenis));

      // Transaksi: mencegah absen ganda dan gagal jika tidak ada internet.
      await FirebaseFirestore.instance.runTransaction((trx) async {
        if ((await trx.get(ref)).exists) {
          throw 'Anda sudah absen $jenis hari ini.';
        }
        if (jenis == 'pulang') {
          final masuk = await trx.get(_absensi.doc(_id(tanggal, 'masuk')));
          if (!masuk.exists) throw 'Anda belum absen masuk hari ini.';
        }
        trx.set(ref, {
          'nama': widget.nama,
          'jenis': jenis,
          'tanggal': tanggal,
          'waktu': FieldValue.serverTimestamp(),
          'latitude': posisi.latitude,
          'longitude': posisi.longitude,
          'akurasi': posisi.accuracy,
        });
      });

      if (!mounted) return;
      setState(() {
        _lokasiTerakhir = 'Lat: ${posisi.latitude}\nLng: ${posisi.longitude}';
      });
      _pesan('Absen $jenis berhasil', Colors.green);
    } catch (e) {
      if (mounted) _pesan('Gagal: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _pesan(String teks, Color warna) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(teks), backgroundColor: warna),
    );
  }

  Widget _tombol(String label, String jenis) {
    return Expanded(
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF5B9BD5),
          padding: const EdgeInsets.symmetric(vertical: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        onPressed: _loading ? null : () => _absen(jenis),
        child: Text(label, style: const TextStyle(fontSize: 18)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Halo, ${widget.nama}')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'PRESENSI',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _tombol('MASUK', 'masuk'),
                const SizedBox(width: 12),
                _tombol('PULANG', 'pulang'),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading) const LinearProgressIndicator(),
            if (_lokasiTerakhir != null) Text(_lokasiTerakhir!),
            const Divider(height: 32),
            const Text('Riwayat Absen', style: TextStyle(fontSize: 18)),
            Expanded(child: _daftarRiwayat()),
          ],
        ),
      ),
    );
  }

  Widget _daftarRiwayat() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _riwayat,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        DateTime waktu(Map<String, dynamic> d) =>
            (d['waktu'] as Timestamp?)?.toDate() ?? DateTime.now();

        final data = snapshot.data!.docs.map((e) => e.data()).toList()
          ..sort((a, b) => waktu(b).compareTo(waktu(a)));

        if (data.isEmpty) {
          return const Center(child: Text('Belum ada data absen'));
        }
        return ListView.builder(
          itemCount: data.length,
          itemBuilder: (context, i) {
            final d = data[i];
            final w = waktu(d);
            final masuk = d['jenis'] == 'masuk';
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                masuk ? Icons.login : Icons.logout,
                color: masuk ? Colors.green : Colors.orange,
              ),
              title: Text(
                '${(d['jenis'] as String).toUpperCase()} - '
                '${_tanggal(w)} ${_dua(w.hour)}:${_dua(w.minute)}',
              ),
              subtitle: Text('${d['latitude']}, ${d['longitude']}'),
            );
          },
        );
      },
    );
  }
}