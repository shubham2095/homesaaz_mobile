// lib/features/locations/location_repository.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/paged_response.dart';
import '../../core/providers.dart';
import '../access/access_provider.dart';

class LocationRow {
  LocationRow(this.raw);
  final Map<String, dynamic> raw;

  int get id => asInt(raw['LocationID']) ?? 0;
  String get code => (raw['Locationcode'] ?? '').toString();
  String get name => (raw['LocationName'] ?? '').toString();
  String get address => (raw['LocationAddress'] ?? '').toString();
  String get gst =>
      (raw['GSTDisplay'] ?? raw['GST'] ?? '').toString().trim();
  String get colorHex => (raw['Color'] ?? '').toString();

  /// The location's own sales database (Floor Wise Sales / Document Download).
  String get databaseName => (raw['DatabaseName'] ?? '').toString().trim();

  factory LocationRow.fromJson(Map<String, dynamic> j) => LocationRow(j);
}

/// Editable columns beyond the basics: the sales database and the bank details
/// printed at the foot of the location's Invoice / Quotation / Performa /
/// Receipt PDFs. The server's save rewrites every one of them from the request
/// — a field it doesn't receive becomes NULL — so the app must always load and
/// send them all.
const kLocationExtraFields = <String>[
  'DatabaseName',
  'BankName',
  'BankHolder',
  'BankAccNo',
  'BankIFSC',
  'BankBranch',
];

final locationRepositoryProvider = Provider((ref) => LocationRepository(ref));

class LocationRepository {
  LocationRepository(this.ref);
  final Ref ref;

  Future<PagedResponse<LocationRow>> list(int page, String search) async {
    final body = await ref.read(apiClientProvider).listRaw(
          '/locations/datatable',
          page: page,
          perPage: AppConfig.pageSize,
          search: search,
        );
    final res = PagedResponse.parse(body, LocationRow.fromJson,
        page: page, perPage: AppConfig.pageSize);
    // Only the locations this user was granted.
    final access = await ref.read(userAccessProvider.future);
    if (access.isAdmin || access.locationIds == null) return res;
    return PagedResponse<LocationRow>(
      items: res.items.where((l) => access.canLocation(l.id)).toList(),
      meta: res.meta,
      extra: res.extra,
    );
  }

  /// One location with EVERY editable column, for the edit form.
  ///
  /// `GET /locations/{id}` leaves the bank columns out, so any of
  /// [kLocationExtraFields] it didn't send is taken from `/locations/all`.
  /// If that can't be done this THROWS: a form that doesn't know the current
  /// values must not save, because saving would erase them. (A column the
  /// database doesn't have is absent from both, and the server won't write it.)
  Future<Map<String, dynamic>> getOne(int id) async {
    final api = ref.read(apiClientProvider);
    final one = ((await api.getData('/locations/$id')) as Map).cast<String, dynamic>();
    if (kLocationExtraFields.every(one.containsKey)) return one;

    final all = (await api.getData('/locations/all')) as List;
    for (final row in all.whereType<Map>()) {
      if (asInt(row['LocationID']) == id) {
        return {...row.cast<String, dynamic>(), ...one};
      }
    }
    throw ApiException(
        'Could not read this location\'s current details, so it can\'t be '
        'edited right now (saving would erase them).');
  }

  /// Create ([id] == null) or update.
  Future<void> save({
    int? id,
    required String name,
    String? code, // required by API on create, ignored on edit
    String? address,
    String? gst,
    String? colorHex, // '#RRGGBB' or null
    /// [kLocationExtraFields] -> value. Sent in full, empty strings included
    /// (empty clears the field on the server).
    required Map<String, String> extra,
  }) async {
    final valid = RegExp(r'^#[0-9A-Fa-f]{6}$');
    final fields = <String, dynamic>{
      'LocationName': name,
      'LocationAddress': address ?? '',
      'GST': gst ?? '',
      for (final key in kLocationExtraFields) key: extra[key] ?? '',
    };
    if (id != null) {
      fields['LocationID'] = id;
    } else {
      fields['Locationcode'] = code ?? '';
    }
    if (colorHex != null && valid.hasMatch(colorHex)) {
      fields['Color'] = colorHex;
    }
    await ref.read(apiClientProvider).postForm('/locations/save', fields: fields);
  }

  Future<void> delete(int id) async {
    await ref.read(apiClientProvider).deleteRaw('/locations/$id');
  }
}
