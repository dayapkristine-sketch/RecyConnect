/// The 47 barangays of Oroquieta City (source: PhilAtlas).
/// Before an offer is accepted, collectors and junk shops only see the
/// barangay, never the pinned house location.
const List<String> kOroquietaBarangays = [
  'Apil',
  'Binuangan',
  'Bolibol',
  'Buenavista',
  'Bunga',
  'Buntawan',
  'Burgos',
  'Canubay',
  'Ciriaco C. Pastrano',
  'Clarin Settlement',
  'Dolipos Alto',
  'Dolipos Bajo',
  'Dulapo',
  'Dullan Norte',
  'Dullan Sur',
  'Lamac Lower',
  'Lamac Upper',
  'Langcangan Lower',
  'Langcangan Proper',
  'Langcangan Upper',
  'Layawan',
  'Loboc Lower',
  'Loboc Upper',
  'Malindang',
  'Mialen',
  'Mobod',
  'Paypayan',
  'Pines',
  'Poblacion I',
  'Poblacion II',
  'Rizal Lower',
  'Rizal Upper',
  'San Vicente Alto',
  'San Vicente Bajo',
  'Sebucal',
  'Senote',
  'Taboc Norte',
  'Taboc Sur',
  'Talairon',
  'Talic',
  'Tipan',
  'Toliyok',
  'Tuyabang Alto',
  'Tuyabang Bajo',
  'Tuyabang Proper',
  'Victoria',
  'Villaflor',
];

/// Finds the barangay mentioned in a free-text address, if any.
/// Longer names are checked first so "Tuyabang Alto" wins over "Tuyabang".
String? guessBarangay(String address) {
  final text = address.toLowerCase();
  final sorted = [...kOroquietaBarangays]
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final b in sorted) {
    if (text.contains(b.toLowerCase())) return b;
  }
  // "Lower Lamac" style spellings.
  for (final b in sorted) {
    final parts = b.split(' ');
    if (parts.length == 2 &&
        text.contains('${parts[1]} ${parts[0]}'.toLowerCase())) {
      return b;
    }
  }
  return null;
}

String areaLabelFor(String? barangay) =>
    barangay == null || barangay.isEmpty
    ? 'Oroquieta City'
    : '$barangay, Oroquieta City';
