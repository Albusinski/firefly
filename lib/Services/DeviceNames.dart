final _generic = RegExp(
  r'^(wireless|wi-?fi|p2p|direct|android|device|client|unknown|mobile)([\s_\-]*(client|device|direct|p2p|phone|[0-9a-f]{2,8}))*$',
  caseSensitive: false,
);
final _macLike = RegExp(
  r'^([0-9a-f]{2}[:\-]){5}[0-9a-f]{2}$',
  caseSensitive: false,
);

bool isGenericDeviceName(String? name) {
  final t = (name ?? '').trim();
  return t.isEmpty || _macLike.hasMatch(t) || _generic.hasMatch(t);
}

const _categories = <int, String>{
  1: 'Computer',
  2: 'Input device',
  3: 'Printer',
  4: 'Camera',
  5: 'Storage',
  6: 'Network device',
  7: 'Display',
  8: 'Multimedia device',
  9: 'Gaming device',
  10: 'Phone',
  11: 'Audio device',
  12: 'Docking device',
};

String? deviceTypeLabel(String? primaryType) {
  if (primaryType == null) return null;
  final m = RegExp(r'^(\d+)-[0-9a-fA-F]{8}-(\d+)$')
      .firstMatch(primaryType.trim());
  if (m == null) return null;
  final cat = int.parse(m.group(1)!);
  final sub = int.parse(m.group(2)!);
  if (cat == 10) return sub >= 4 ? 'Smartphone' : 'Phone';
  if (cat == 1 && sub == 9) return 'Tablet';
  return _categories[cat];
}

String addressSuffix(String address) {
  final parts = address.split(RegExp(r'[:\-]'));
  if (parts.length < 2) return address;
  return '${parts[parts.length - 2]}:${parts.last}'.toUpperCase();
}

String resolveDeviceName({
  String? username,
  String? model,
  String? rawName,
  String? deviceType,
  required String address,
}) {
  final u = username?.trim() ?? '';
  if (u.isNotEmpty) return u;
  if (!isGenericDeviceName(rawName)) return rawName!.trim();
  final mdl = model?.trim() ?? '';
  if (mdl.isNotEmpty) return mdl;
  return '${deviceTypeLabel(deviceType) ?? 'Wi-Fi Direct device'} ${addressSuffix(address)}';
}
